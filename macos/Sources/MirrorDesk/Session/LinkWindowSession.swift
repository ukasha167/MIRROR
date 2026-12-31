import CoreVideo
import Foundation
import MirrorLink
import MirrorRenderer

/// A window's session over the link. It survives a change of network and up to 70 s without one.
public final class LinkWindowSession: WindowSession, @unchecked Sendable {
    private enum Input {
        case control(Data)
        case home
        case tasks(TaskRequest)
        case screen(ScreenRequest)
        case apps(AppRequest)
        case resize(ResizeDisplay)
        case trackpad(TrackpadStep, old: [Data])
        case text(TextInput)
        case pause(Bool)
    }

    /// One start, from its request to its end.
    private struct Run {
        let number: Int
        let player: LinkMediaPlayer
        var opening: Task<LinkSession, any Error>?
        var session: LinkSession?
        /// One task sends them, so they keep their order.
        var input: AsyncStream<Input>.Continuation?
        /// A picture was lost before `session` was known.
        var needsKeyFrame = false
    }

    public let followsPhone = true
    public let hasHome = true
    public let hasTasks = true
    public let hasApps = true
    public var onPicture: (@Sendable (CVPixelBuffer) -> Void)?
    public var onEvent: (@Sendable (WindowSessionEvent) -> Void)?

    private let findLink: @Sendable () -> PhoneLink?
    private let makePlayer: MakePlayer
    private let lock = NSLock()
    private var run: Run?
    /// Counts each `endRun`, also those without a run.
    private var runs = 0

    typealias MakePlayer = @Sendable (
        _ onPicture: @escaping @Sendable (CVPixelBuffer) -> Void, _ onEvent: @escaping @Sendable (LinkMediaPlayer.Event) -> Void
    ) -> LinkMediaPlayer

    public convenience init(link: PhoneLink) { self.init(findLink: { link }) }

    /// For a window that opens before the link is there. A start without one fails.
    convenience init(findLink: @escaping @Sendable () -> PhoneLink?) {
        self.init(findLink: findLink) { onPicture, onEvent in
            LinkMediaPlayer(onPicture: { picture, _ in onPicture(picture) }, onEvent: onEvent)
        }
    }

    /// Tests give a player without a loudspeaker.
    convenience init(link: PhoneLink, makePlayer: @escaping MakePlayer) { self.init(findLink: { link }, makePlayer: makePlayer) }

    private init(findLink: @escaping @Sendable () -> PhoneLink?, makePlayer: @escaping MakePlayer) {
        self.findLink = findLink
        self.makePlayer = makePlayer
    }

    /// The session on the link while one runs. The checks on a real phone use it.
    public var session: LinkSession? { lock.withLock { run?.session } }

    public func start(_ config: NativeMirrorConfig, on phone: PhoneEndpoint, app: String?) async throws {
        guard let link = findLink() else { throw LinkWindowError(.notConnected) }
        let request = try OpenSession(config, app: app)
        let number = endRun()
        let player = makePlayer(
            { [weak self] picture in if let self, isCurrent(number) { onPicture?(picture) } },
            { [weak self] in self?.received($0, in: number) })
        // Under one lock, so that a `stop` finds either no task or all of it.
        let opening: Task<LinkSession, any Error>? = lock.withLock {
            guard runs == number else { return nil }
            let opening = Task { try await link.openSession(request, sink: player) }
            run = Run(number: number, player: player, opening: opening)
            return opening
        }
        guard let opening else {
            player.close()
            throw CancellationError()
        }

        let session: LinkSession
        do {
            session = try await opening.value
        } catch let failure as LinkFailure {
            throw LinkWindowError(failure)
        }
        let (inputs, feed) = AsyncStream<Input>.makeStream()
        let needsKeyFrame: Bool? = lock.withLock {
            guard run?.number == number else { return nil }
            run?.opening = nil
            run?.session = session
            run?.input = feed
            return run?.needsKeyFrame
        }
        guard let needsKeyFrame else {
            await session.close()
            throw CancellationError()
        }
        Task { [weak self] in
            for await input in inputs {
                switch input {
                case .control(let message): try? await session.sendControl(message)
                case .pause(let isPaused): try? await session.setVideoPaused(isPaused)
                case .home: await self?.openHome(session, in: number)
                case .tasks(let request): await self?.ask(request, session, in: number)
                case .screen(let request): await self?.ask(request, session, in: number)
                case .apps(let request): await self?.ask(request, session, in: number)
                case .resize(let size):
                    let old = ScrcpyControlEncoder.resizeDisplay(width: Int(size.width), height: Int(size.height))
                    try? await session.resize(size, old: old)
                case .trackpad(let step, let old): try? await session.trackpad(step, old: old)
                case .text(let input): try? await session.type(input)
                }
            }
        }
        if needsKeyFrame { try? await session.requestKeyFrame() }
        send(.live, in: number)
        Task { [weak self] in
            for await event in session.events { self?.received(event, in: number) }
        }
    }

    public func stop() { _ = endRun() }

    /// Returns the number for the next run. Another `stop` makes that number useless.
    private func endRun() -> Int {
        let (old, number) = lock.withLock {
            defer { run = nil }
            runs += 1
            return (run, runs)
        }
        guard let old else { return number }
        old.player.close()
        old.opening?.cancel()
        old.input?.finish()
        if let session = old.session { Task { await session.close() } }
        return number
    }

    public func sendControl(_ message: Data) {
        _ = lock.withLock { run?.input }?.yield(.control(message))
    }

    public func resize(_ size: ResizeDisplay) {
        _ = lock.withLock { run?.input }?.yield(.resize(size))
    }

    public func trackpad(_ step: TrackpadStep, old: [Data]) {
        _ = lock.withLock { run?.input }?.yield(.trackpad(step, old: old))
    }

    public func type(_ input: TextInput) {
        _ = lock.withLock { run?.input }?.yield(.text(input))
    }

    public func pauseVideo(_ isPaused: Bool) {
        _ = lock.withLock { run?.input }?.yield(.pause(isPaused))
    }

    public func openHome() {
        _ = lock.withLock { run?.input }?.yield(.home)
    }

    public func ask(_ request: TaskRequest) {
        _ = lock.withLock { run?.input }?.yield(.tasks(request))
    }

    public func ask(_ request: ScreenRequest) {
        _ = lock.withLock { run?.input }?.yield(.screen(request))
    }

    public func ask(_ request: AppRequest) {
        _ = lock.withLock { run?.input }?.yield(.apps(request))
    }

    private func ask(_ request: AppRequest, _ session: LinkSession, in number: Int) async {
        do throws(LinkFailure) {
            try await session.ask(request)
        } catch .notSupported {
            switch request {
            // An older helper. Home works without it.
            case .checkUninstall, .uninstall: break
            case .list, .icon, .launch: send(.noApps, in: number)
            }
        } catch {
            // Without a connection nobody answers. The catalog retries when the phone is back.
        }
    }

    private func ask(_ request: ScreenRequest, _ session: LinkSession, in number: Int) async {
        do throws(LinkFailure) {
            try await session.ask(request)
        } catch .notSupported {
            switch request {
            // The wallpaper comes over the cable then.
            case .wallpaper: return
            case .getQuickSettings, .setQuickSetting: send(.noQuickSettings, in: number)
            case .reserveBars, .checkHidden, .goBack, .openOnPhone: send(.noBars, in: number)
            }
        } catch {
            // Without a connection nobody answers. The window asks again when the phone is back.
        }
    }

    private func ask(_ request: TaskRequest, _ session: LinkSession, in number: Int) async {
        do throws(LinkFailure) {
            try await session.ask(request)
        } catch .notSupported {
            send(.noTasks, in: number)
        } catch {
            // Without a connection nobody answers, and the switcher stops waiting by itself.
        }
    }

    private func openHome(_ session: LinkSession, in number: Int) async {
        do throws(LinkFailure) {
            try await session.openHome()
        } catch .notSupported {
            send(.noHome("Mirror's helper on the phone is too old for Mirror Home. Connect the cable once to update it."), in: number)
        } catch {
            // Without a connection it is dropped, like all input at that time.
        }
    }

    // MARK: - Events

    private func isCurrent(_ number: Int) -> Bool { lock.withLock { run?.number == number } }

    private func send(_ event: WindowSessionEvent, in number: Int) {
        if isCurrent(number) { onEvent?(event) }
    }

    private func received(_ event: LinkMediaPlayer.Event, in number: Int) {
        switch event {
        case .size(let width, let height):
            send(.size(CGSize(width: width, height: height)), in: number)
        case .noSound(let reason):
            send(.note("No phone sound: \(reason)"), in: number)
        case .needsKeyFrame:
            let session: LinkSession? = lock.withLock {
                guard run?.number == number else { return nil }
                if run?.session == nil { run?.needsKeyFrame = true }
                return run?.session
            }
            // Without a connection there is nothing to ask for: the next one starts with a key frame.
            if let session { Task { try? await session.requestKeyFrame() } }
        }
    }

    private func received(_ event: LinkSession.Event, in number: Int) {
        let player = lock.withLock { run?.number == number ? run?.player : nil }
        switch event {
        case .opened(let opened):
            send(.display(Int(opened.displayId)), in: number)
        case .quality(.good):
            send(.live, in: number)
        case .quality(.weak):
            send(.weak, in: number)
        case .quality(.lost):
            player?.restSound()
            send(.reconnecting, in: number)
        case .home(let result):
            switch result.outcome {
            case .opened: break
            case .notInstalled:
                send(.noHome("Mirror's app on the phone is missing or too old for Mirror Home. Install the current one."), in: number)
            case .failed: send(.noHome("The phone could not open Mirror Home: \(result.detail)"), in: number)
            }
        case .task(let answer):
            send(.task(answer), in: number)
        case .screen(let news):
            send(.screen(news), in: number)
        case .app(let answer):
            send(.app(answer), in: number)
        case .soundFailed(let failure):
            player?.restSound()
            send(.note("No phone sound: \(failure.localizedDescription)"), in: number)
        case .ended(.closedOnMac), .device:
            break
        case .ended(.lost):
            send(.ended("the phone did not come back"), in: number)
        case .ended(.byPhone(let reason)):
            if reason == .stoppedOnPhone { send(.stoppedOnPhone, in: number) }
            send(.ended("the phone ended the session (\(reason))"), in: number)
        }
    }
}

/// Why a window could not show the phone over the link, in words for the user.
struct LinkWindowError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) { self.description = description }

    init(_ failure: LinkFailure) {
        self.init([failure.errorDescription, failure.recoverySuggestion].compactMap(\.self).joined(separator: " "))
    }
}

extension OpenSession {
    /// The link shows virtual displays only: the phone's own screen still goes over adb.
    init(_ config: NativeMirrorConfig, app: String?) throws(LinkWindowError) {
        guard case .desk(let width, let height, let dpi) = config.mode, let width = UInt16(exactly: width),
              let height = UInt16(exactly: height), let dpi = UInt16(exactly: dpi) else {
            throw LinkWindowError("The link shows virtual displays of at most 65535 pixels a side, not \(config.mode).")
        }
        self.init(
            // `PhoneLink` chooses the real id.
            session: UUID(), width: width, height: height, dpi: dpi, maxFps: UInt8(NativeMirrorConfig.maxFps),
            systemBars: !config.soloApp, videoCodec: .h265, bitRate: UInt32(config.videoBitRate),
            audioCodec: config.audio ? .pcm : .none, startApp: app ?? "")
    }
}
