import Foundation

/// The connections of one session on one path.
struct LinkRoute: Sendable {
    /// The helper gives up on a new display after 10 s and says why. Wait a little longer.
    static let displayLimit = Duration.seconds(12)

    /// Later routes have higher numbers.
    let number: Int
    let path: LinkPath
    let opened: SessionOpened
    let control: LinkConnection
    let video: LinkConnection
    let audio: LinkConnection?
    /// Why there is no sound although the session asked for it.
    let soundFailure: LinkFailure?
    /// What the phone sent on `control` before `SessionOpened`.
    let early: [LinkMessage]

    /// Opens or resumes the session of `request` on `path`. After an error nothing stays open.
    /// `beforeOpenSession` runs when the phone answered there and still uses the old path.
    static func open(
        _ number: Int, _ path: LinkPath, _ request: OpenSession, isResume: Bool,
        credentials: LinkCredentials, clock: any LinkClock, beforeOpenSession: @Sendable () async -> Void
    ) async throws(LinkFailure) -> LinkRoute {
        let control = try await LinkConnection.open(path, credentials: credentials, clock: clock)
        do {
            await beforeOpenSession()
            try Task.checkCancellation()
            try control.send(request)
            let waiting = LinkFailure.silent(waitingFor: "SessionOpened", after: displayLimit)
            let answered = Task {
                try await withDeadline(displayLimit, clock, else: waiting) { try await answer(to: request, on: control) }
            }
            // A cancelled read closes the connection. The phone would then go on to make a display
            // that nobody can close, so a new session waits for the answer even when it is cancelled.
            let (opened, early) = try await withTaskCancellationHandler {
                try await answered.value
            } onCancel: {
                if isResume { answered.cancel() }
            }
            try Task.checkCancellation()
            async let sound = openSound(path, request, credentials, clock)
            let video = try await LinkConnection.open(path, .video, session: request.session, credentials: credentials, clock: clock)
            let (audio, soundFailure) = await sound
            return LinkRoute(
                number: number, path: path, opened: opened, control: control, video: video,
                audio: audio, soundFailure: soundFailure, early: early
            )
        } catch {
            // A new display would stay on the phone for 70 s.
            if isResume { control.close() } else { control.close(after: CloseSession(session: request.session)) }
            throw LinkFailure(error)
        }
    }

    /// `endingSession` also removes the display from the phone.
    func close(endingSession: Bool = false) {
        if endingSession { control.close(after: CloseSession(session: opened.session)) } else { control.close() }
        video.close()
        audio?.close()
    }

    private static func answer(to request: OpenSession, on control: LinkConnection) async throws -> (SessionOpened, [LinkMessage]) {
        var early: [LinkMessage] = []
        while let message = try await control.next() {
            switch message {
            case .sessionOpened(let opened) where opened.session == request.session:
                return (opened, early)
            case .scrcpyDevice:
                // The clipboard, from a session that was running already.
                early.append(message)
            case .linkReport, .phoneScreen:
                // The size of the phone's screen comes on every control connection. `PhoneLink` reads it on its own.
                break
            default:
                throw LinkFailure.unexpected(message.payload.messageType, expected: "SessionOpened for this session")
            }
        }
        throw LinkFailure.closed(waitingFor: "SessionOpened")
    }

    /// A session without sound is better than no session.
    private static func openSound(
        _ path: LinkPath, _ request: OpenSession, _ credentials: LinkCredentials, _ clock: any LinkClock
    ) async -> (LinkConnection?, LinkFailure?) {
        guard request.audioCodec != .none else { return (nil, nil) }
        do {
            return (try await LinkConnection.open(path, .audio, session: request.session, credentials: credentials, clock: clock), nil)
        } catch {
            return (nil, error)
        }
    }
}
