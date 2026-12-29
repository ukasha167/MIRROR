import Foundation
import Network
@testable import MirrorLink

/// A phone with a running helper. It speaks the protocol over real TLS and follows the rules of
/// protocol/README.md for sessions: a resumed session closes the old control connection at once and
/// the old video connection at the first key frame on the new one.
///
/// Each frame it sends carries the next number, so a test can see a gap or a repeat.
actor LinkFakePhone {
    struct Settings: Sendable {
        var major = LinkVersion.major
        var minor = LinkVersion.minor
        var home = HomeResult(outcome: .opened, detail: "")
        /// The apps on the display. Any other task belongs to the phone's owner.
        var tasks: [TaskInfo] = []
        /// Installed launchable apps for link 1.5 tests.
        var apps: [AppEntry] = []
        /// False: the phone takes the connection and says nothing.
        var answersHello = true
        /// Sent right after Welcome on each control connection, as the helper does since 1.3.
        var screen: PhoneScreen? = PhoneScreen(width: 1080, height: 2340, dpi: 420)
        /// Sent right after Welcome on every connection.
        var afterWelcome = Data()
        /// Sent in place of Welcome.
        var insteadOfWelcome: Data?
        /// False: a new video connection gets its configuration and then nothing.
        var sendsKeyFrames = true
        var openSessionFailure: Failure?
        /// What each new video connection starts with. A test with a real picture sets both.
        var video = VideoConfig(codec: .h265, width: 1080, height: 2340, parameterSets: Data([1]))
        var keyFrame = VideoFrame(timeUs: 0, keyFrame: true, data: Data(count: 8))
        var sound = AudioConfig(codec: .opus, sampleRate: 48000, channels: 2, setup: Data())
        var delay = Duration.zero
        /// How late each input arrives on its connection, as on a slow network.
        var inputDelay = Duration.zero
    }

    private final class Session {
        var control: (socket: LinkFakeSocket, path: UInt16)?
        var video: (socket: LinkFakeSocket, path: UInt16)?
        var nextVideo: (socket: LinkFakeSocket, path: UInt16)?
        var audio: (socket: LinkFakeSocket, path: UInt16)?
    }

    nonisolated let identity: MacIdentity
    nonisolated let mac: MacIdentity
    private var settings = Settings()
    private var listeners: [LinkFakeListener] = []
    private var sockets: [ObjectIdentifier: LinkFakeSocket] = [:]
    private var paths: [ObjectIdentifier: UInt16] = [:]
    private var sessions: [UUID: Session] = [:]
    private var silentPaths: Set<UInt16> = []
    private var frames: UInt32 = 0
    private(set) var received: [LinkMessage] = []
    private(set) var accepted = 0
    /// The control connection that spoke last about drags and copies.
    private var shares: LinkFakeSocket?
    /// What came over the files channel.
    private(set) var files = LinkFakeFiles()

    /// `quiet` leaves out what no test of single connections asks for.
    init(mac: MacIdentity, quiet: Bool = false) throws {
        if quiet { settings.screen = nil }
        identity = try MacIdentity()
        self.mac = mac
    }

    /// Opens one more way in.
    func addPath(_ kind: LinkPath.Kind = .lastAddress) async throws -> LinkPath {
        let port = LinkBox<UInt16>(0)
        let listener = try await LinkFakeListener(identity: identity, mac: mac.certificate) { [weak self] socket in
            Task { await self?.serve(socket, on: port.value) }
        }
        port.value = listener.port
        listeners.append(listener)
        return LinkPath(kind, host: "127.0.0.1", port: listener.port, helperPort: 47113)!
    }

    nonisolated func credentials(mac other: MacIdentity? = nil, phone: Data? = nil) throws -> LinkCredentials {
        try LinkCredentials(identity: other ?? mac, phoneCertificate: phone ?? identity.certificate, build: "test")
    }

    // What a test can do to the phone

    func change(_ edit: @Sendable (inout Settings) -> Void) { edit(&settings) }

    /// The path stays open and carries nothing, like Wi-Fi out of range.
    func silence(_ path: LinkPath) { silentPaths.insert(path.port) }
    func unsilence(_ path: LinkPath) { silentPaths.remove(path.port) }

    /// Closes every connection, like a cable that is pulled. The path takes new ones. The helper
    /// ends TCP without a word in TLS, and so does this unless `politely` is true.
    func cut(politely: Bool = false) {
        sockets.values.forEach { politely ? $0.close() : $0.connection.forceCancel() }
        sockets = [:]
    }

    /// The same for one path only.
    func cut(_ path: LinkPath) {
        for (id, socket) in sockets where paths[id] == path.port {
            socket.connection.forceCancel()
            sockets[id] = nil
        }
    }

    /// Nothing listens any more, and every connection is gone.
    func stop() async {
        for listener in listeners { await listener.stop() }
        listeners = []
        cut(politely: true)
    }

    func forgetSessions() { sessions = [:] }

    /// What the helper does 70 s after a session has lost its Mac. One that still has a connection stays.
    func releaseLostSessions() {
        sessions = sessions.filter { $0.value.control.map { sockets[ObjectIdentifier($0.socket)] != nil } ?? false }
    }

    func sendFrame(key: Bool = false) {
        frames += 1
        for session in sessions.values { send(VideoFrame(timeUs: UInt64(frames), keyFrame: key, data: Data(count: 8)), to: session) }
    }

    func share(_ messages: [any LinkPayload]) { for message in messages { shares?.send(message) } }

    /// Any message on the newest video connections, such as a real frame.
    func sendVideo(_ message: some LinkPayload) {
        sessions.values.compactMap { $0.nextVideo ?? $0.video }.forEach { $0.socket.send(message) }
    }

    func sendSound(_ data: Data) {
        sessions.values.compactMap(\.audio).forEach { $0.socket.send(AudioPacket(timeUs: 0, data: data)) }
    }

    /// The input that reached the session, in order.
    var input: [Data] { received.compactMap { if case .scrcpyControl(let control) = $0 { control.message } else { nil } } }

    func count(_ type: LinkMessageType) -> Int { received.count { $0.payload.messageType == type } }

    func sendSound() {
        frames += 1
        for case let audio? in sessions.values.map(\.audio) where !silentPaths.contains(audio.path) {
            audio.socket.send(AudioPacket(timeUs: UInt64(frames), data: Data(count: 8)))
        }
    }

    func sendControl(_ message: some LinkPayload) {
        sessions.values.compactMap(\.control).forEach { $0.socket.send(message) }
    }

    /// Bytes on the video connection as they are, for frames that are cut off or wrong.
    func sendRawVideo(_ bytes: Data) { sessions.values.compactMap(\.video).forEach { $0.socket.send(bytes) } }

    func closeVideo() { sessions.values.compactMap(\.video).forEach { $0.socket.close() } }

    /// True when a session has a new video connection that waits for a key frame.
    var isSwitching: Bool { sessions.values.contains { $0.nextVideo != nil } }
    var openConnections: Int { sockets.count }
    var held: Set<UUID> { Set(sessions.keys) }

    // The helper

    private func serve(_ socket: LinkFakeSocket, on path: UInt16) async {
        accepted += 1
        sockets[ObjectIdentifier(socket)] = socket
        paths[ObjectIdentifier(socket)] = path
        defer {
            socket.close()
            sockets[ObjectIdentifier(socket)] = nil
            paths[ObjectIdentifier(socket)] = nil
        }
        do {
            guard case .hello(let hello)? = try await socket.next() else { return }
            received.append(.hello(hello))
            if settings.delay > .zero { try await Task.sleep(for: settings.delay) }
            if !settings.answersHello || silentPaths.contains(path) { return try await wait(socket) }
            if let other = settings.insteadOfWelcome {
                socket.send(other)
                return try await wait(socket)
            }
            if hello.channel != .control, hello.channel != .files, sessions[hello.session] == nil {
                socket.send(Failure(code: .unknownSession, detail: "no such session"))
                return try await wait(socket)
            }
            await socket.open(hello.channel)
            socket.send(Welcome(major: settings.major, minor: settings.minor, build: "fake", model: "Fake", heldSessions: UInt8(sessions.count)))
            if hello.channel == .control, settings.minor >= 3, let screen = settings.screen { socket.send(screen) }
            if !settings.afterWelcome.isEmpty { socket.send(settings.afterWelcome) }
            attach(socket, hello, path)
            if hello.channel == .files { return try await serveFiles(socket, path) }
            while let message = try await socket.next() {
                // Like the helper: input counts only on the session's newest control connection.
                if [.scrcpyControl, .openHome, .listTasks, .resizeDisplay].contains(message.payload.messageType) {
                    if settings.inputDelay > .zero { try await Task.sleep(for: settings.inputDelay) }
                    if !drivesSession(socket) { continue }
                }
                received.append(message)
                if !silentPaths.contains(path) { answer(message, socket, path) }
            }
        } catch {
            // The Mac is gone, or a test cut the connection.
        }
    }

    private func serveFiles(_ socket: LinkFakeSocket, _ path: UInt16) async throws {
        var id: UUID?
        while let message = try await socket.next() {
            received.append(message)
            if silentPaths.contains(path) { continue }
            if case .openTransfer(let open) = message { id = open.transfer }
            if case .openShared(let open) = message { id = open.file }
            if case .fetchFile(let fetch) = message {
                for part in files.fetch(fetch) { socket.send(part) }
                if files.cutsFetch() {
                    // What was sent has to arrive first.
                    try await Task.sleep(for: .milliseconds(100))
                    return cut()
                }
                continue
            }
            guard let id else { return }
            for answer in files.answer(message, id) { socket.send(answer) }
            if case .dropTransfer = message { return }
            if files.cutsNow() { return cut() }
        }
    }

    func changeFiles(_ edit: @Sendable (inout LinkFakeFiles) -> Void) { edit(&files) }

    private func drivesSession(_ socket: LinkFakeSocket) -> Bool { sessions.values.contains { $0.control?.socket === socket } }

    private func wait(_ socket: LinkFakeSocket) async throws {
        while try await socket.next() != nil {}
    }

    private func attach(_ socket: LinkFakeSocket, _ hello: Hello, _ path: UInt16) {
        guard let session = sessions[hello.session] else { return }
        if hello.channel == .audio {
            session.audio?.socket.close()
            session.audio = (socket, path)
            socket.send(settings.sound)
            return
        }
        guard hello.channel == .video else { return }
        socket.send(settings.video)
        if session.video == nil { session.video = (socket, path) } else { session.nextVideo = (socket, path) }
        guard settings.sendsKeyFrames else { return }
        if settings.keyFrame.timeUs == 0 { return sendFrame(key: true) }
        sessions.values.forEach { send(settings.keyFrame, to: $0) }
    }

    private func send(_ frame: VideoFrame, to session: Session) {
        if frame.keyFrame, let next = session.nextVideo {
            session.video?.socket.close()
            session.video = next
            session.nextVideo = nil
        }
        guard let video = session.video, !silentPaths.contains(video.path) else { return }
        video.socket.send(frame)
    }

    private func answer(_ message: LinkMessage, _ socket: LinkFakeSocket, _ path: UInt16) {
        if message.payload.messageType.since >= 15 { shares = socket }
        switch message {
        case .ping(let ping):
            socket.send(Pong(sequence: ping.sequence, macTimeUs: ping.macTimeUs, phoneTimeUs: 1))
        case .openSession(let request):
            if let failure = settings.openSessionFailure { return socket.send(failure) }
            let old = sessions[request.session]
            // The end of a connection does not get through a silent path either.
            if let control = old?.control, control.socket !== socket, !silentPaths.contains(control.path) { control.socket.close() }
            let session = old ?? Session()
            session.control = (socket, path)
            sessions[request.session] = session
            socket.send(SessionOpened(session: request.session, resumed: old != nil, displayId: 7, width: request.width, height: request.height))
        case .closeSession(let request):
            sessions[request.session] = nil
            socket.send(SessionEnded(session: request.session, reason: .closedByMac))
        case .openHome:
            socket.send(settings.home)
        case .listTasks(let list):
            for var info in settings.tasks {
                info.request = list.request
                socket.send(info)
            }
            socket.send(TaskList(request: list.request, outcome: .done, count: UInt8(settings.tasks.count), detail: ""))
        case .getTaskPicture(let get) where settings.tasks.contains { $0.task == get.task }:
            socket.send(TaskPicture(request: get.request, task: get.task, width: 0, height: 0, jpeg: Data(), icon: Data()))
        case .getTaskPicture(let get):
            socket.send(TaskResult(request: get.request, task: get.task, outcome: .notOnDisplay, detail: ""))
        case .taskCommand(let command):
            let isHere = settings.tasks.contains { $0.task == command.task }
            socket.send(TaskResult(request: command.request, task: command.task, outcome: isHere ? .done : .notOnDisplay, detail: ""))
        case .listApps(let list):
            for var entry in settings.apps {
                entry.request = list.request
                socket.send(entry)
            }
            socket.send(AppList(request: list.request, outcome: .done, count: UInt16(settings.apps.count), detail: "", iconCorner: 500))
        case .getAppIcon(let get):
            socket.send(AppIcon(request: get.request, component: get.component, profile: get.profile, png: Data([1, 2, 3]), startColor: 0xFF336699))
        case .launchApp(let launch):
            socket.send(LaunchResult(request: launch.request, outcome: .done, detail: ""))
        case .requestKeyFrame where settings.keyFrame.timeUs == 0:
            sendFrame(key: true)
        default:
            break
        }
    }
}

extension LinkPath {
    var port: UInt16 {
        guard case .hostPort(_, let port) = endpoint else { return 0 }
        return port.rawValue
    }
}
