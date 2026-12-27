import Foundation

/// A display on the phone with its picture, sound and input. It lives above the connections: it
/// keeps its id while `PhoneLink` moves it from one path to another.
///
/// `PhoneLink` makes sessions and calls `move`. Everyone else uses the public methods.
public actor LinkSession {
    /// How long a new path may take from `SessionOpened` to its first key frame.
    static let keyFrameLimit = Duration.seconds(5)
    static let emptyDisplayWait = Duration.milliseconds(500)

    public nonisolated let id: UUID
    public nonisolated let events: AsyncStream<Event>
    nonisolated let signals: AsyncStream<Signal>
    /// The latest time from a ping to its answer.
    public private(set) var roundTrip: Duration?

    private let request: OpenSession
    private let credentials: LinkCredentials
    let clock: any LinkClock
    private let eventFeed: AsyncStream<Event>.Continuation
    private let signalFeed: AsyncStream<Signal>.Continuation

    private let intake: MediaIntake
    var beat: Heartbeat
    private var bitRate: BitRateControl
    private var ticker: Task<Void, Never>?
    private var signalled = LinkHealth.good
    private var quality = Quality.good
    private var isPaused = false
    /// True after the first picture arrived. From then on a new path resumes the session.
    private var hasOpened = false
    private(set) var hasEnded = false

    /// The route that delivers, and a newer one that has no key frame yet.
    private(set) var current: LinkRoute?
    private(set) var next: LinkRoute?
    private var lastRoute = 0
    /// The number of the route that `move` works on.
    private(set) var moving: Int?
    private var opening: Task<LinkRoute, any Error>?
    private var takeover: AsyncStream<Result<Void, LinkFailure>>.Continuation?
    /// The phone closed the old control connection for the new one. The old picture goes on till then.
    private(set) var currentIsBroken = false
    /// Not nil while input waits for the new route.
    var held: HeldInput?
    /// The ping that `holdInput` waits for. The stream ends with its answer.
    var confirming: (sequence: UInt32, feed: AsyncStream<Void>.Continuation)?

    init(_ request: OpenSession, credentials: LinkCredentials, sink: any LinkMediaSink, clock: any LinkClock) {
        id = request.session
        self.request = request
        self.credentials = credentials
        self.clock = clock
        intake = MediaIntake(sink: sink, clock: clock)
        beat = Heartbeat(now: clock.now)
        bitRate = BitRateControl(target: request.bitRate)
        (events, eventFeed) = AsyncStream.makeStream()
        (signals, signalFeed) = AsyncStream.makeStream()
    }

    deinit {
        current?.close()
        next?.close()
    }

    /// The path in use, or nil while there is none.
    public var path: LinkPath? { current?.path }

    // For the app

    /// A covered window pauses the picture. The pause also holds after a move to another path.
    public func setVideoPaused(_ paused: Bool) throws(LinkFailure) {
        isPaused = paused
        try send(SetVideoPaused(paused: paused))
    }

    /// Ends the session on the phone too.
    public func close() {
        end(.closedOnMac)
    }

    /// Closes the connections without a word to the phone, as a network that ends does. The link
    /// then resumes the session. For the Mac's sleep, and for checks on a real phone.
    public func dropConnections() {
        guard !hasEnded else { return }
        opening?.cancel()
        abandonNext(.cancelled)
        moving = nil
        loseCurrent()
        releaseInput(to: nil)
    }

    // What PhoneLink does

    /// Opens the session on `path`, or moves it there. While an old path works, it delivers until
    /// the first key frame of the new one, and goes on after an error. Without one there is nothing
    /// to protect, so this waits for a picture only `emptyDisplayWait`: a display with nothing on it
    /// sends none until an app draws, and a slow app may take longer than any limit here. After the
    /// wait the new path counts in any case: the phone has moved the session, and no longer listens
    /// to the old one, even when that one did not close.
    /// A newer call ends an older one with `cancelled`.
    func move(to path: LinkPath) async throws(LinkFailure) {
        guard !hasEnded else { throw .notConnected }
        // Two routes that open at once would take the session from each other on the phone.
        opening?.cancel()
        abandonNext(.cancelled)
        lastRoute += 1
        let number = lastRoute
        moving = number
        do {
            let route = try await openRoute(number, path)
            guard !hasEnded, moving == number, !Task.isCancelled else {
                discard(route)
                throw LinkFailure.cancelled
            }
            let (results, feed) = AsyncStream<Result<Void, LinkFailure>>.makeStream(bufferingPolicy: .bufferingOldest(1))
            takeover = feed
            next = route
            eventFeed.yield(.opened(route.opened))
            // A new display is empty, and this input was for the old one.
            releaseInput(to: route.opened.resumed ? route.control : nil)
            if let failure = route.soundFailure { eventFeed.yield(.soundFailed(failure)) }
            route.early.forEach { receive($0, from: number) }
            read(route.control, number)
            for media in [route.video, route.audio] { if let media { intake.read(media, number, for: self) } }

            let waiting = LinkFailure.silent(waitingFor: "a key frame from \(path)", after: Self.keyFrameLimit)
            do {
                try await withDeadline(current == nil ? Self.emptyDisplayWait : Self.keyFrameLimit, clock, else: waiting) {
                    for await result in results { return try result.get() }
                    throw LinkFailure.cancelled
                }
            } catch let failure as LinkFailure where failure == waiting && (moving == number || current?.number == number) {
                // The key frame may have come at the last moment. Then this does nothing.
                takeOver(number)
            }
        } catch {
            let failure = LinkFailure(error)
            guard moving == number else { throw failure }
            abandonNext(failure)
            moving = nil
            if currentIsBroken { loseCurrent() }
            releaseInput(to: current?.control)
            throw failure
        }
    }

    /// Ends the session without a word to the phone, which is out of reach.
    func giveUp() {
        end(.lost)
    }

    /// Where the Mac sends. The phone closes the old one as soon as a new path resumes the session.
    var control: LinkConnection? { (next ?? current)?.control }

    // Routes

    private func openRoute(_ number: Int, _ path: LinkPath) async throws -> LinkRoute {
        let task = Task { [request, credentials, clock, hasOpened] in
            try await LinkRoute.open(
                number, path, request, isResume: hasOpened, credentials: credentials, clock: clock
            ) { [weak self] in await self?.holdInput(for: number) } as LinkRoute
        }
        opening = task
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    /// Does nothing for the current route, whose first picture may come long after it took over.
    func takeOver(_ number: Int) {
        guard let route = next, route.number == number else { return }
        current?.close()
        current = route
        next = nil
        moving = nil
        currentIsBroken = false
        beat = Heartbeat(now: clock.now)
        bitRate = bitRate.onNewPath()
        roundTrip = nil
        if hasOpened {
            // The phone starts each connection unpaused, and may have a new encoder.
            if isPaused { try? route.control.send(SetVideoPaused(paused: true)) }
            try? route.control.send(SetBitRate(bitsPerSecond: bitRate.target))
            signalFeed.yield(.starved(false))
        }
        hasOpened = true
        signalled = .good
        signalFeed.yield(.health(.good))
        reportQuality()
        takeover?.yield(.success(()))
        takeover = nil
        startTicker()
    }

    private func abandonNext(_ failure: LinkFailure) {
        takeover?.yield(.failure(failure))
        takeover = nil
        if let next { discard(next) }
        next = nil
    }

    private func discard(_ route: LinkRoute) {
        // Nobody will come back for a display that never showed a picture.
        route.close(endingSession: hasEnded || !hasOpened)
    }

    private func loseCurrent() {
        current?.close()
        current = nil
        currentIsBroken = false
        ticker?.cancel()
        beat.connectionLost()
        signalHealth()
    }

    private func read(_ connection: LinkConnection, _ number: Int) {
        Task { [weak self] in
            var failure: LinkFailure?
            do throws(LinkFailure) {
                while let message = try await connection.next() { await self?.receive(message, from: number) }
            } catch {
                failure = error
            }
            await self?.closed(connection.channel, number, failure)
        }
    }

    func closed(_ channel: Channel, _ number: Int, _ failure: LinkFailure?) {
        guard !hasEnded else { return }
        if channel == .audio {
            // A plain close says nothing: the phone closes all connections of a path together.
            guard number == current?.number, let failure else { return }
            if case .closed = failure { return }
            eventFeed.yield(.soundFailed(failure))
        } else if number == next?.number {
            takeover?.yield(.failure(failure ?? .closed(waitingFor: "messages on \(channel)")))
        } else if number == current?.number {
            confirming?.feed.finish()
            if moving == nil { loseCurrent() } else { currentIsBroken = true }
        }
    }

    // Messages

    private func receive(_ message: LinkMessage, from number: Int) {
        let isCurrent = number == current?.number
        guard !hasEnded, isCurrent || number == next?.number else { return }
        if current != nil {
            beat.heard(now: clock.now)
            signalHealth()
        }
        switch message {
        case .pong(let pong):
            if isCurrent, let confirming, pong.sequence == confirming.sequence { confirming.feed.finish() }
            if current != nil, let time = beat.roundTrip(pong, now: clock.now) { roundTrip = time }
        case .linkReport(let report):
            if isCurrent { adjustBitRate(report) }
        case .scrcpyDevice(let device):
            eventFeed.yield(.device(device.message))
        case .phoneScreen:
            // `PhoneLink` has it from its own connection.
            break
        case .homeResult(let result):
            eventFeed.yield(.home(result))
        case .taskInfo, .taskList, .taskPicture, .taskResult:
            if let answer = TaskAnswer(message) { eventFeed.yield(.task(answer)) }
        case .frontApp, .phoneStatus, .barsReserved, .hiddenResult, .backResult, .openedOnPhone, .phoneStyle, .appOnPhone, .confirmOnPhone,
             .phoneWallpaper, .textField, .textCaret, .hardKeyboard, .appDepth, .backTarget, .quickSettingsState:
            if let news = ScreenNews(message) { eventFeed.yield(.screen(news)) }
        case .appEntry, .appList, .appsChanged, .appIcon, .launchResult, .uninstallResult:
            if let answer = AppAnswer(message) { eventFeed.yield(.app(answer)) }
        case .sessionEnded(let ended) where ended.session == id && ended.reason == .macSilent:
            // The Mac was away, for example asleep. The user still wants the window: resume.
            closed(.control, number, .phone(.unknownSession, "the phone ended the session because the Mac was silent"))
        case .sessionEnded(let ended) where ended.session == id:
            end(.byPhone(ended.reason))
        default:
            closed(.control, number, .unexpected(message.payload.messageType, expected: "messages for this session"))
        }
    }

    private func adjustBitRate(_ report: LinkReport) {
        let old = bitRate
        bitRate = old.next(report, roundTrip: roundTrip)
        if bitRate.target != old.target { try? send(SetBitRate(bitsPerSecond: bitRate.target)) }
        if bitRate.isStarved != old.isStarved { signalFeed.yield(.starved(bitRate.isStarved)) }
        reportQuality()
    }

    // Time

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self, clock] in
            while let next = await self?.tick() {
                do { try await clock.sleep(until: next) } catch { return }
            }
        }
    }

    /// Nil when there is nothing to wait for any more.
    private func tick() -> Duration? {
        guard !hasEnded, current != nil, !Task.isCancelled else { return nil }
        beat.heardMedia(at: intake.lastHeard)
        // A dead connection reports its error to the reader.
        if let ping = beat.step(now: clock.now) { try? control?.send(ping) }
        signalHealth()
        return beat.nextStep
    }

    func signalHealth() {
        intake.reportsNext(beat.health != .good)
        reportQuality()
        guard beat.health != signalled else { return }
        signalled = beat.health
        signalFeed.yield(.health(beat.health))
    }

    private func reportQuality() {
        let now: Quality = switch beat.health {
        case .lost: .lost
        case .late: .weak
        case .good: bitRate.isStarved ? .weak : .good
        }
        guard now != quality else { return }
        quality = now
        eventFeed.yield(.quality(now))
    }

    private func end(_ reason: End) {
        guard !hasEnded else { return }
        hasEnded = true
        intake.close()
        held = nil
        ticker?.cancel()
        opening?.cancel()
        takeover?.yield(.failure(.cancelled))
        // The phone listens to the newest control connection. A second CloseSession does no harm.
        current?.close(endingSession: reason == .closedOnMac)
        next?.close(endingSession: reason == .closedOnMac)
        current = nil
        next = nil
        eventFeed.yield(.ended(reason))
        eventFeed.finish()
        signalFeed.yield(.ended)
        signalFeed.finish()
    }
}
