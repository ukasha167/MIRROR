import Foundation
import Network
import CoreMedia
import CoreVideo

/// Runs `scrcpy-server` on the phone through adb, and its video, audio and control sockets.
public final class ScrcpyStreamClient: @unchecked Sendable {
    public enum StreamState: Equatable, Sendable {
        case idle
        case starting
        case streaming(width: Int, height: Int, codec: VideoCodec)
        case failed(String)
    }

    /// The scrcpy version our server fork is based on. The server refuses any other.
    /// `scripts/build-scrcpy-server.sh` and `scripts/package-macos.sh` name the same one.
    public static let serverProtocolVersion = "5.2"

    /// Called on the decoder's thread for each picture, in order.
    public var onPixelBuffer: (@Sendable (CVPixelBuffer, CMTime) -> Void)?
    public var onVideoDimensionsChanged: (@Sendable (CGSize) -> Void)?
    public var onStateChanged: (@Sendable (StreamState) -> Void)?
    public var onDeviceName: (@Sendable (String, VideoCodec) -> Void)?
    /// Raw server output (stdout and stderr), in chunks as they arrive.
    public var onServerLog: (@Sendable (String) -> Void)?

    private let ioQueue = DispatchQueue(label: "dev.mirror.scrcpy.stream", qos: .userInteractive)
    private let stateLock = NSLock()

    private var activeSessionID: UUID?
    private var serverProcess: Process?
    private var serverStderrBuffer = Data()
    private var video: VideoStream?
    private var controlConnection: NWConnection?
    private var audioStream: ScrcpyAudioStream?
    private var heartbeat: Heartbeat?
    private var negotiatedCodec: VideoCodec = .h265
    private var forwardedPort: UInt16?
    private var activeSerial: String?
    private var activeAdbPath: String?
    private var pendingStartApp: String?
    private var options = ServerOptions()

    /// Session settings beyond codec and size. `serverPath` must match `serverProtocolVersion`.
    public struct ServerOptions: Sendable, Equatable {
        public var serverPath: String?
        public var videoBitRate = 8_000_000
        /// Extra `key=value` server arguments, such as `new_display=1600x1000/200`.
        public var extraArguments: [String] = []
        /// Phone audio played on the Mac as raw PCM (1.5 Mbit/s). The phone's speaker goes quiet
        /// while the session captures it.
        public var audio = false
        /// Needs the server from our fork: the stock one ends the session at the first beat.
        public var heartbeat: Heartbeat.Pace?
        public init(serverPath: String? = nil, videoBitRate: Int = 8_000_000, extraArguments: [String] = [],
                    audio: Bool = false, heartbeat: Heartbeat.Pace? = nil) {
            self.serverPath = serverPath
            self.videoBitRate = videoBitRate
            self.extraArguments = extraArguments
            self.audio = audio
            self.heartbeat = heartbeat
        }
    }

    public init() {}

    deinit {
        stop()
    }

    /// Starts embedded mirroring against `serial` using `adbPath`. Tries `preferredCodec` first and falls back to H.264 if H.265 fails.
    public func start(
        serial: String,
        adbPath: String,
        preferredCodec: VideoCodec = .h265,
        maxSize: Int = 1920,
        maxFps: Int = 60,
        initialPackage: String? = nil,
        options: ServerOptions = ServerOptions()
    ) async throws {
        self.options = options
        do {
            try await startAttempt(serial: serial, adbPath: adbPath, codec: preferredCodec, maxSize: maxSize, maxFps: maxFps, initialPackage: initialPackage)
        } catch {
            guard preferredCodec == .h265 else {
                onStateChanged?(.failed(error.localizedDescription))
                throw error
            }
            try await startAttempt(serial: serial, adbPath: adbPath, codec: .h264, maxSize: maxSize, maxFps: maxFps, initialPackage: initialPackage)
        }
    }

    /// Sends raw scrcpy control message bytes (see `ScrcpyControlEncoder`).
    public func sendControl(_ data: Data) {
        ioQueue.async { [weak self] in
            guard let self, let controlConn = self.controlConnection else { return }
            controlConn.send(content: data, completion: .contentProcessed { _ in })
        }
    }

    /// Tears down video/control sockets, terminates the remote server process, and removes `adb forward`.
    public func stop() {
        removeForward()
        let (proc, video, control, audio) = stateLock.withLock {
            activeSessionID = nil
            let s = (serverProcess, self.video, controlConnection, audioStream)
            heartbeat?.stop()
            heartbeat = nil
            audioStream = nil
            serverProcess = nil
            self.video = nil
            controlConnection = nil
            activeSerial = nil
            activeAdbPath = nil
            pendingStartApp = nil
            return s
        }

        video?.stop()
        control?.cancel()
        audio?.stop()
        if let proc, proc.isRunning { proc.terminate() }
        onStateChanged?(.idle)
    }

    /// Closes the listening port. Open connections carry on, so this runs as soon as the last
    /// one is up: then even a crash of this app leaves no port behind.
    private func removeForward() {
        let (serial, adb, port) = stateLock.withLock {
            defer { forwardedPort = nil }
            return (activeSerial, activeAdbPath, forwardedPort)
        }
        guard let adb, let serial, let port else { return }
        DispatchQueue.global(qos: .utility).async {
            _ = try? ScrcpyAdbTransport.runAdbSync(adbPath: adb, arguments: ["-s", serial, "forward", "--remove", "tcp:\(port)"])
        }
    }

    private func startAttempt(
        serial: String,
        adbPath: String,
        codec: VideoCodec,
        maxSize: Int,
        maxFps: Int,
        initialPackage: String?
    ) async throws {
        stop()

        let sessionID = UUID()
        onStateChanged?(.starting)

        let names = ServerSession()
        guard let serverPath = options.serverPath else { throw ScrcpyStreamError.serverBinaryNotFound(searchedPaths: []) }
        try await ScrcpyAdbTransport.runAdbAsync(adbPath: adbPath, arguments: ["-s", serial, "push", serverPath, names.remoteFile])

        let localPort = try ScrcpyAdbTransport.allocateLoopbackPort()
        try await ScrcpyAdbTransport.runAdbAsync(
            adbPath: adbPath,
            arguments: ["-s", serial, "forward", "tcp:\(localPort)", names.socketName]
        )

        let proc = buildServerProcess(adbPath: adbPath, serial: serial, names: names, codec: codec, maxSize: maxSize, maxFps: maxFps, sessionID: sessionID)
        stateLock.withLock {
            activeSessionID = sessionID
            activeSerial = serial
            activeAdbPath = adbPath
            forwardedPort = localPort
            serverProcess = proc
            serverStderrBuffer.removeAll(keepingCapacity: false)
            negotiatedCodec = codec
            pendingStartApp = initialPackage
        }

        do {
            try proc.run()
            let socket = try await connectVideo(port: localPort, sessionID: sessionID, proc: proc)
            // The server accepts its sockets in order: video, audio, control.
            var audio: ScrcpyAudioStream?
            if options.audio {
                let audioConn = try await ScrcpyAdbTransport.connectLoopback(port: localPort, queue: ioQueue)
                audio = ScrcpyAudioStream(connection: audioConn)
                audio?.onLog = { [weak self] in self?.onServerLog?("[mirror] \($0)\n") }
            }
            let controlConn = try await ScrcpyAdbTransport.connectLoopback(port: localPort, queue: ioQueue)

            let videoStream = makeVideoStream(socket, sessionID: sessionID)
            stateLock.withLock {
                guard activeSessionID == sessionID else {
                    videoStream.stop()
                    controlConn.cancel()
                    audio?.stop()
                    return
                }
                video = videoStream
                controlConnection = controlConn
                audioStream = audio
                heartbeat = options.heartbeat.map { pace in
                    Heartbeat(pace, queue: ioQueue) { [weak self] in self?.sendControl($0) }
                }
            }
            audio?.start(firstData: nil)

            videoStream.start()

            let package = stateLock.withLock {
                defer { pendingStartApp = nil }
                return pendingStartApp
            }
            if let package, !package.isEmpty { sendControl(ScrcpyControlEncoder.startApp(packageName: package)) }
        } catch {
            stop()
            throw error
        }
    }

    private func buildServerProcess(
        adbPath: String,
        serial: String,
        names: ServerSession,
        codec: VideoCodec,
        maxSize: Int,
        maxFps: Int,
        sessionID: UUID
    ) -> Process {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: adbPath)
        let remoteArgs = [
            "CLASSPATH=\(names.remoteFile)",
            "app_process", "/", "com.genymobile.scrcpy.Server", Self.serverProtocolVersion,
            "scid=\(names.id)", "tunnel_forward=true", "video=true", "audio=\(options.audio)", "control=true",
            "video_codec=\(codec == .h265 ? "h265" : "h264")", "max_size=\(maxSize)", "max_fps=\(maxFps)",
            "video_bit_rate=\(options.videoBitRate)", "send_dummy_byte=true", "send_device_meta=true",
            "send_frame_meta=true", "send_stream_meta=true"
        ] + (options.audio ? ["audio_codec=raw"] : [])
            + (options.heartbeat.map { [$0.serverArgument] } ?? []) + options.extraArguments
        proc.arguments = ["-s", serial, "shell"] + remoteArgs

        let stderrPipe = Pipe()
        let stdoutPipe = Pipe()
        proc.standardError = stderrPipe
        proc.standardOutput = stdoutPipe

        let handler: @Sendable (FileHandle) -> Void = { [weak self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty, let self else { return }
            self.onServerLog?(String(decoding: chunk, as: UTF8.self))
            self.stateLock.withLock {
                if self.serverStderrBuffer.count < 8192 {
                    self.serverStderrBuffer.append(chunk)
                }
            }
        }
        stderrPipe.fileHandleForReading.readabilityHandler = handler
        stdoutPipe.fileHandleForReading.readabilityHandler = handler

        proc.terminationHandler = { [weak self] terminated in
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            guard let self else { return }
            let active = self.stateLock.withLock { self.activeSessionID == sessionID }
            if active, terminated.terminationReason != .uncaughtSignal {
                let output = self.stateLock.withLock {
                    String(data: self.serverStderrBuffer, encoding: .utf8) ?? ""
                }.trimmingCharacters(in: .whitespacesAndNewlines)
                if !output.isEmpty {
                    self.onStateChanged?(.failed(output))
                }
            }
        }
        return proc
    }

    /// adb accepts a connection before the server listens and then closes it, so this tries
    /// until the server's dummy byte arrives.
    private func connectVideo(port: UInt16, sessionID: UUID, proc: Process) async throws -> LoopbackSocket {
        for _ in 0..<40 {
            guard stateLock.withLock({ activeSessionID == sessionID }) else {
                throw ScrcpyStreamError.handshakeTimeout(reason: "Cancelled")
            }
            if !proc.isRunning {
                let msg = stateLock.withLock { String(data: serverStderrBuffer, encoding: .utf8) ?? "" }
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                throw ScrcpyStreamError.processExitedPrematurely(exitCode: proc.terminationStatus, output: msg)
            }
            if let socket = try await ScrcpyAdbTransport.connectVideo(port: port) { return socket }
            try await Task.sleep(nanoseconds: 60_000_000)
        }
        throw ScrcpyStreamError.handshakeTimeout(reason: "scrcpy video socket did not emit dummy byte")
    }

    private func makeVideoStream(_ socket: LoopbackSocket, sessionID: UUID) -> VideoStream {
        let keyFrames = KeyFrameRequester(queue: ioQueue) { [weak self] in
            self?.sendControl(ScrcpyControlEncoder.resetVideo())
        }
        return VideoStream(source: socket) { [weak self] event in
            guard let self, stateLock.withLock({ activeSessionID == sessionID }) else { return }
            switch event {
            case .opened(let deviceName, let codec):
                // The server sends this after it has accepted every socket.
                removeForward()
                stateLock.withLock { negotiatedCodec = codec }
                onDeviceName?(deviceName, codec)
            case .size(let width, let height):
                onVideoDimensionsChanged?(CGSize(width: width, height: height))
                onStateChanged?(.streaming(width: width, height: height, codec: stateLock.withLock { negotiatedCodec }))
            case .picture(let picture, let pts):
                onPixelBuffer?(picture, pts)
            case .needsKeyFrame(let reason):
                if keyFrames.request() { onServerLog?("[mirror] video: \(reason). Asked for a key frame.\n") }
            case .keyFrame:
                keyFrames.keyFrameArrived()
            case .ended(let error):
                // A clean close counts too: the server exited, and no more frames will come.
                onStateChanged?(.failed(error.localizedDescription))
            }
        }
    }
}
