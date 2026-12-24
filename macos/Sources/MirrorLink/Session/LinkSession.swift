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
    private let clock: any LinkClock
    private let sink: any LinkMediaSink
    private let eventFeed: AsyncStream<Event>.Continuation
    private let signalFeed: AsyncStream<Signal>.Continuation

    private var gate = MediaGate()
    private var beat: Heartbeat
    private var bitRate: BitRateControl
    private var ticker: Task<Void, Never>?
    private var signalled = LinkHealth.good
    private var quality = Quality.good
    private var isPaused = false
    /// True after the first picture arrived. From then on a new path resumes the session.
    private var hasOpened = false
    private var hasEnded = false

    /// The route that delivers, and a newer one that has no key frame yet.
    private var current: LinkRoute?
    private var next: LinkRoute?
    private var lastRoute = 0
    /// The number of the route that `move` works on.
    private var moving: Int?
    private var opening: Task<LinkRoute, any Error>?
    private var takeover: AsyncStream<Result<Void, LinkFailure>>.Continuation?
    /// The phone closes the old control connection as soon as the new one asks for the session. The
    /// old picture goes on until the new one starts.
    private var currentIsBroken = false

    init(_ request: OpenSession, credentials: LinkCredentials, sink: any LinkMediaSink, clock: any LinkClock) {
        id = request.session
        self.request = request
        self.credentials = credentials
        self.clock = clock
        self.sink = sink
        beat = Heartbeat(now: clock.now)
        bitRate = BitRateControl(target: request.bitRate)
        (events, eventFeed) = AsyncStream.makeStream()
        (signals, signalFeed) = AsyncStream.makeStream()
    }

    deinit {
        current?.close()
        next?.close()
    }

    /// Session ids of Mirror start with `4d52`, "MR", so that nobody takes them for another program's.
    static func newID() -> UUID {
        var bytes = UUID().uuid
        bytes.0 = 0x4d
        bytes.1 = 0x52
        return UUID(uuid: bytes)
    }

    /// The path in use, or nil while there is none.
    public var path: LinkPath? { current?.path }

    // For the app
    /// Sends one scrcpy control message. Throws while no connection is up.
    public func sendControl(_ message: Data) throws(LinkFailure) {
        try send(ScrcpyControl(message: message))
    }

    public func requestKeyFrame() throws(LinkFailure) {
        try send(RequestKeyFrame())
    }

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
    /// then looks for the phone and resumes the session. Only checks on a real phone need this.
    public func dropConnections() {
        guard !hasEnded else { return }
        loseCurrent()
    }

    private func send(_ message: some LinkPayload) throws(LinkFailure) {
        guard let control else { throw .notConnected }
        try control.send(message)
    }

    // What PhoneLink does

    /// Opens the session on `path`, or moves it there. While an old path works, it delivers until
    /// the first key frame of the new one, and goes on after an error. Without one there is nothing
    /// to protect, so this waits for a picture only `emptyDisplayWait`: a display with nothing on it
    /// sends none until an app draws, and a slow app may take longer than any limit here.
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
            if let failure = route.soundFailure { eventFeed.yield(.soundFailed(failure)) }
            route.early.forEach { receive($0, from: number) }
            read(route.control, number)
            read(route.video, number)
            if let audio = route.audio { read(audio, number) }

            let waiting = LinkFailure.silent(waitingFor: "a key frame from \(path)", after: Self.keyFrameLimit)
            do {
                try await withDeadline(current == nil ? Self.emptyDisplayWait : Self.keyFrameLimit, clock, else: waiting) {
                    for await result in results { return try result.get() }
                    throw LinkFailure.cancelled
                }
            } catch let failure as LinkFailure where failure == waiting && moving == number && (current == nil || currentIsBroken) {
                takeOver(number)
            }
        } catch {
            let failure = LinkFailure(error)
            guard moving == number else { throw failure }
            abandonNext(failure)
            moving = nil
            if currentIsBroken { loseCurrent() }
            throw failure
        }
    }

    /// Ends the session without a word to the phone, which is out of reach.
    func giveUp() {
        end(.lost)
    }

    /// Where the Mac sends. The phone closes the old one as soon as a new path resumes the session.
    private var control: LinkConnection? { (next ?? current)?.control }

    // Routes

    private func openRoute(_ number: Int, _ path: LinkPath) async throws -> LinkRoute {
        let task = Task { [request, credentials, clock, hasOpened] in
            try await LinkRoute.open(number, path, request, isResume: hasOpened, credentials: credentials, clock: clock) as LinkRoute
        }
        opening = task
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func takeOver(_ number: Int) {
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

    private func closed(_ channel: Channel, _ number: Int, _ failure: LinkFailure?) {
        guard !hasEnded else { return }
        if channel == .audio {
            // A plain close says nothing: the phone closes all connections of a path together.
            guard number == current?.number, let failure else { return }
            if case .closed = failure { return }
            eventFeed.yield(.soundFailed(failure))
        } else if number == next?.number {
            takeover?.yield(.failure(failure ?? .closed(waitingFor: "messages on \(channel)")))
        } else if number == current?.number {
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
        case .videoConfig, .videoFrame, .audioConfig, .audioPacket:
            gate.pass(message, from: number).forEach { deliver($0) }
        case .pong(let pong):
            if current != nil, let time = beat.roundTrip(pong, now: clock.now) { roundTrip = time }
        case .linkReport(let report):
            if isCurrent { adjustBitRate(report) }
        case .scrcpyDevice(let device):
            eventFeed.yield(.device(device.message))
        case .sessionEnded(let ended) where ended.session == id && ended.reason == .macSilent:
            // The Mac was away, for example asleep. The user still wants the window: resume.
            closed(.control, number, .phone(.unknownSession, "the phone ended the session because the Mac was silent"))
        case .sessionEnded(let ended) where ended.session == id:
            end(.byPhone(ended.reason))
        default:
            closed(.control, number, .unexpected(message.payload.messageType, expected: "messages for this session"))
        }
    }

    private func deliver(_ output: MediaGate.Output) {
        switch output {
        case .tookOver(let route): takeOver(route)
        case .videoConfig(let config): sink.videoConfig(config)
        case .videoFrame(let frame): sink.videoFrame(frame)
        case .audioConfig(let config): sink.audioConfig(config)
        case .audioPacket(let packet): sink.audioPacket(packet)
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
        // A dead connection reports its error to the reader.
        if let ping = beat.step(now: clock.now) { try? control?.send(ping) }
        signalHealth()
        return beat.nextStep
    }

    private func signalHealth() {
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
