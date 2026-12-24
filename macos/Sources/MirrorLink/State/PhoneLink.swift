import Foundation
import os

/// Owns the link to the phone: its state, the search for the phone and every session. Nothing else
/// in the app may start a connection.
///
/// `LinkStatus` decides. This actor carries the decisions out and reports what happened.
public actor PhoneLink {
    static let searchLimit = Duration.seconds(5)
    /// Short, because a new try finds a network that came back sooner than an old one does.
    static let reconnectLimit = Duration.seconds(2)
    static let reconnectPause = Duration.milliseconds(250)

    struct Entry {
        let session: LinkSession
        var health = LinkHealth.good
        /// Nil while the phone answers.
        var lostAt: Duration?
        var isStarved = false
        /// Until the first picture. Such a session is not moved: it fails or succeeds where it is.
        var isOpening = true

        mutating func heard(_ new: LinkHealth, now: Duration) {
            health = new
            lostAt = new == .lost ? lostAt ?? now : nil
        }
    }

    /// The present state, then each change. Comes again when `phone.screen` changes. For one reader.
    public nonisolated let states: AsyncStream<LinkState>
    /// True when a search for the phone starts, false when it ended, with `lastFailure` set after a failed
    /// one. Only the newest value waits. For one reader.
    public nonisolated let searches: AsyncStream<Bool>
    public private(set) var phone: PairedPhone?
    /// Why the last search found nothing. Nil after a success.
    public private(set) var lastFailure: LinkFailure?
    public var state: LinkState { status.state }

    private let store: any PairingStore
    let finders: [any LinkFinder]
    private let triggers: [any LinkTrigger]
    private let macSleep: (any MacSleep)?
    private let build: String
    let clock: any LinkClock
    private let stateFeed: AsyncStream<LinkState>.Continuation
    private let searchFeed: AsyncStream<Bool>.Continuation
    /// How long each step of a reconnect takes, without addresses:
    /// `/usr/bin/log show --last 10m --predicate 'subsystem == "dev.mirror.link"'`
    private let log = Logger(subsystem: "dev.mirror.link", category: "state")

    private var status = LinkStatus()
    var credentials: LinkCredentials?
    private var watchers: [Task<Void, Never>] = []
    var sessions: [UUID: Entry] = [:]
    /// A control connection without a session. It proves that the helper answers.
    private var idle: LinkConnection?
    private var search: (number: Int, scope: LinkEffect.Scope, task: Task<Void, Never>)?
    private var searchCount = 0
    var giveUp: Task<Void, Never>?
    /// The Mac sleeps, or is about to. No search starts.
    var isAsleep = false

    /// `build` is this app's build, for the phone's log.
    public init(
        store: any PairingStore, finders: [any LinkFinder], triggers: [any LinkTrigger],
        sleep: (any MacSleep)? = nil, build: String, clock: any LinkClock = SystemLinkClock()
    ) {
        self.store = store
        self.finders = finders
        self.triggers = triggers
        macSleep = sleep
        self.build = build
        self.clock = clock
        (states, stateFeed) = AsyncStream.makeStream()
        (searches, searchFeed) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        stateFeed.yield(.notSetUp)
    }

    // What the app calls

    /// Loads the pairing and starts to look for the phone. Call it once.
    public func start() async throws {
        guard watchers.isEmpty else { return }
        watchers = triggers.map { trigger in
            Task { [weak self] in
                await trigger.watch { [weak self] in await self?.handle(.pathsChanged) }
            }
        }
        if let macSleep {
            watchers.append(Task { [weak self] in
                await macSleep.watch { [weak self] in await self?.handle($0) }
            })
        }
        try await loadPairing()
    }

    /// Call this after `UsbPairing.pair`.
    public func loadPairing() async throws {
        guard let phone = try await store.phone(), let identity = try await store.identity() else { return }
        credentials = try LinkCredentials(identity: identity, phoneCertificate: phone.certificate, build: build)
        self.phone = phone
        handle(.paired)
    }

    /// Ends every session and deletes the pairing on this Mac.
    public func forget() async throws {
        handle(.forgotten)
        try await store.save(nil)
    }

    /// The user wants the phone now.
    public func searchNow() {
        handle(.pathsChanged)
    }

    /// Ends everything. The link cannot start again after this.
    public func stop() async {
        forgetEverything()
        watchers.forEach { $0.cancel() }
        for watcher in watchers { await watcher.value }
        stateFeed.finish()
        searchFeed.finish()
    }

    /// Opens a display on the phone. Returns when its first key frame was delivered to `sink`.
    /// The session id in `request` is replaced by a new one.
    public func openSession(_ request: OpenSession, sink: any LinkMediaSink) async throws(LinkFailure) -> LinkSession {
        guard let credentials else { throw .notPaired }
        if idle == nil, search?.scope != .everywhere, status.state != .reconnecting { startSearch(.everywhere) }
        // A cable that arrives now replaces the search by another one.
        while idle == nil, status.state != .reconnecting, let search { await search.task.value }
        guard let path = idle?.path else { throw lastFailure ?? .notConnected }

        var request = request
        request.session = LinkSession.newID()
        let session = LinkSession(request, credentials: credentials, sink: sink, clock: clock)
        sessions[session.id] = Entry(session: session)
        Task { [weak self] in
            for await signal in session.signals { await self?.received(signal, from: session.id) }
        }
        do {
            try await session.move(to: path)
        } catch {
            sessions[session.id] = nil
            // The others may have ended in the meantime.
            if sessions.isEmpty { handle(.sessionsEnded) }
            await session.close()
            throw error
        }
        // It may have ended, or the link may have been stopped, while the picture was on its way.
        guard sessions[session.id] != nil else { throw .cancelled }
        sessions[session.id]?.isOpening = false
        handle(.sessionOpened)
        reportHealth()
        // A cable may have come in the meantime.
        if let better = idle?.path, better != path { await moveSessions(to: better) }
        return session
    }

    // State

    func handle(_ event: LinkEvent) {
        let (next, effects) = status.after(event)
        let old = status.state
        status = next
        if next.state != old {
            log.notice("\(String(describing: old), privacy: .public) to \(String(describing: next.state), privacy: .public)")
            stateFeed.yield(next.state)
        }
        if next.state != .reconnecting {
            giveUp?.cancel()
            giveUp = nil
        }
        effects.forEach(perform)
    }

    private func perform(_ effect: LinkEffect) {
        switch effect {
        case .search(let scope): startSearch(scope)
        case .searchAgainSoon: startSearch(.everywhere, after: Self.reconnectPause)
        case .stopSearch: stopSearch()
        case .giveUpLater: giveUpLater()
        case .dropIdleConnection: dropIdle()
        case .endSessions:
            for entry in sessions.values { Task { await entry.session.giveUp() } }
        case .forgetEverything: forgetEverything()
        }
    }

    private func forgetEverything() {
        stopSearch()
        dropIdle()
        giveUp?.cancel()
        for entry in sessions.values { Task { await entry.session.close() } }
        sessions = [:]
        phone = nil
        credentials = nil
    }

    // Search

    private func startSearch(_ scope: LinkEffect.Scope, after pause: Duration = .zero) {
        guard !isAsleep, let phone, let credentials else { return }
        // A search everywhere includes the cable, but its look at the cable may be over: run it again.
        let scope = search?.scope == .everywhere ? .everywhere : scope
        stopSearch()
        searchCount += 1
        let number = searchCount
        let finders = scope == .cable ? finders.filter { $0.kind == .usb } : finders
        if scope == .everywhere { searchFeed.yield(true) }
        let limit = status.state == .reconnecting ? Self.reconnectLimit : Self.searchLimit
        search = (number, scope, Task { [weak self, clock, log] in
            if pause > .zero { try? await clock.sleep(for: pause) }
            let start = clock.now
            let result = Task.isCancelled ? .failure(.cancelled)
                : await LinkSearch.run(finders, for: phone, credentials: credentials, clock: clock, limit: limit)
            log.notice("search \(number) took \(Int((clock.now - start) / .milliseconds(1))) ms: \(Self.outcome(result), privacy: .public)")
            await self?.searchEnded(number, scope, result)
        })
    }

    /// The way to the phone, or the name of the error. The rest of an error may hold an address.
    private static func outcome(_ result: Result<LinkConnection, LinkFailure>) -> String {
        switch result {
        case .success(let connection): String(describing: connection.path.kind)
        case .failure(let failure): String(String(describing: failure).prefix { $0 != "(" })
        }
    }

    func stopSearch() {
        search?.task.cancel()
        search = nil
    }

    private func searchEnded(_ number: Int, _ scope: LinkEffect.Scope, _ result: Result<LinkConnection, LinkFailure>) async {
        guard search?.number == number else {
            if case .success(let connection) = result { connection.close() }
            return
        }
        search = nil
        switch result {
        case .success(let connection):
            lastFailure = nil
            keepIdle(connection)
            searchFeed.yield(false)
            handle(.helperFound)
            // The first answer wins, and Wi-Fi often answers before adb. The cable is still better.
            if scope == .everywhere, connection.path.kind != .usb { startSearch(.cable) }
            await remember(connection)
            await moveSessions(to: connection.path)
        case .failure(let failure) where scope == .everywhere:
            lastFailure = failure
            searchFeed.yield(false)
            handle(.searchFailed)
        case .failure:
            break
        }
    }

    private func remember(_ connection: LinkConnection) async {
        guard var phone else { return }
        if connection.path.kind != .usb, let host = connection.remoteHost { phone.remember(host) }
        if let port = connection.path.helperPort { phone.port = port }
        phone.model = connection.welcome.model
        phone.lastSeen = Date()
        self.phone = phone
        // Losing this costs one slower search. The link works without it.
        try? await store.save(phone)
    }

    private func heard(_ message: PhoneScreen) async {
        guard let screen = ScreenSize(message), phone != nil, phone?.screen != screen else { return }
        phone?.screen = screen
        stateFeed.yield(status.state)
        try? await store.save(phone)
    }

    private func keepIdle(_ connection: LinkConnection) {
        dropIdle()
        idle = connection
        Task { [weak self] in
            // Here the phone tells only the size of its screen. Reading also shows when the connection ends.
            while let message = try? await connection.next() {
                if case .phoneScreen(let screen) = message { await self?.heard(screen) }
            }
            await self?.idleClosed(connection)
        }
    }

    func dropIdle() {
        idle?.close()
        idle = nil
    }

    private func idleClosed(_ connection: LinkConnection) {
        guard idle === connection else { return }
        idle = nil
        handle(.helperLost)
    }

    // Sessions

    var openSessions: [LinkSession] { sessions.values.filter { !$0.isOpening }.map(\.session) }

    private func received(_ signal: LinkSession.Signal, from id: UUID) {
        guard sessions[id] != nil else { return }
        switch signal {
        case .health(let health):
            sessions[id]?.heard(health, now: clock.now)
        case .starved(let starved): sessions[id]?.isStarved = starved
        case .ended:
            sessions[id] = nil
            if sessions.isEmpty { return handle(.sessionsEnded) }
        }
        reportHealth()
        // With another session lost already the state does not change, and its search may be over.
        if sessions[id]?.health == .lost, status.state == .reconnecting, search?.scope != .everywhere {
            startSearch(.everywhere)
        }
    }

    /// The link is as good as its worst session.
    func reportHealth() {
        let open = sessions.values.filter { !$0.isOpening }
        guard let worst = open.map(\.health).max() else { return }
        handle(.starved(open.contains(where: \.isStarved)))
        handle(.health(worst))
    }

    private func moveSessions(to path: LinkPath) async {
        guard !isAsleep else { return }
        for entry in sessions.values where !entry.isOpening {
            let present = await entry.session.path
            // A working cable is never left for a network.
            if entry.health != .lost, present == path || (present?.kind == .usb && path.kind != .usb) { continue }
            Task { [weak self] in
                do throws(LinkFailure) {
                    let start = ContinuousClock.now
                    try await entry.session.move(to: path)
                    self?.log.notice("session back after \(Int((ContinuousClock.now - start) / .milliseconds(1))) ms")
                } catch {
                    await self?.moveFailed(entry.session.id, error)
                }
            }
        }
    }

    private func moveFailed(_ id: UUID, _ failure: LinkFailure) {
        // `cancelled` means that a newer move took over.
        guard sessions[id]?.health == .lost, failure != .cancelled, search?.scope != .everywhere else { return }
        lastFailure = failure
        handle(.searchFailed)
    }
}
