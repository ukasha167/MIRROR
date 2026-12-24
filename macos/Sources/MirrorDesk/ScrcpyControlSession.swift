import Foundation
import Darwin
import MirrorRenderer

public enum ControlSessionError: Error, CustomStringConvertible {
    case socket(String)
    case serverDidNotStart(output: String)

    public var description: String {
        switch self {
        case .socket(let message): return "control socket: \(message)"
        case .serverDidNotStart(let output): return "scrcpy-server did not start: \(output)"
        }
    }
}

/// A scrcpy-server with video and audio off and only the control socket open.
/// The clipboard bridge uses it to exchange SET_CLIPBOARD and CLIPBOARD messages.
///
/// Setup, in order:
/// 1. `adb push` the server to a file of its own (see `ServerSession`).
/// 2. `adb forward tcp:<port> localabstract:scrcpy_<scid as 8 hex digits>`.
/// 3. Start `app_process` through a long-running `adb shell`.
/// 4. Connect to 127.0.0.1:<port>. With `tunnel_forward=true` the server sends one dummy byte
///    first; adb accepts and then closes the socket while the server is not listening yet, so retry.
/// 5. Remove the forward and the server file. The running server needs neither.
public final class ScrcpyControlSession: @unchecked Sendable {
    private static let pace = Heartbeat.Pace.clipboard

    private let adb: AdbClient
    private let serial: String
    private let server: ScrcpyServer
    private let names = ServerSession()
    private let heartbeatQueue = DispatchQueue(label: "dev.mirror.control.heartbeat")
    private var heartbeat: Heartbeat?
    private var port: UInt16 = 0
    private var shell: Process?
    private var fd: Int32 = -1
    private let writeLock = NSLock()
    private var parser = ScrcpyDeviceMessageParser()

    public var onMessage: (@Sendable (ScrcpyDeviceMessage) -> Void)?
    public var onClose: (@Sendable (String) -> Void)?

    private var cleanUp: Task<Void, Never>?

    public init(adb: AdbClient, serial: String, server: ScrcpyServer) {
        self.adb = adb
        self.serial = serial
        self.server = server
    }

    var serverArguments: [String] {
        [
            "-s", serial, "shell",
            "CLASSPATH=\(names.remoteFile)", "app_process", "/", "com.genymobile.scrcpy.Server", server.version,
            "scid=\(names.id)", "log_level=info",
            "video=false", "audio=false", "control=true",
            "tunnel_forward=true", "send_device_meta=false", "cleanup=false", Self.pace.serverArgument,
        ]
    }

    public func start() async throws {
        try await adb.push(serial: serial, local: server.path, remote: names.remoteFile)
        port = try Self.freeLoopbackPort()
        try await adb.forward(serial: serial, localPort: port, remoteSocket: names.socketName)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: adb.adbPath)
        process.arguments = serverArguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch {
            stop()
            throw error
        }
        shell = process

        for _ in 0..<50 {
            if !process.isRunning { break }
            if let connected = try? Self.connectAndReadDummyByte(port: port) {
                fd = connected
                startReader()
                heartbeat = Heartbeat(Self.pace, queue: heartbeatQueue) { [weak self] in self?.send($0) }
                cleanUpStart()
                return
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        stop()
        let output = String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self)
        throw ControlSessionError.serverDidNotStart(output: output)
    }

    public func send(_ data: Data) {
        writeLock.lock()
        defer { writeLock.unlock() }
        guard fd >= 0 else { return }
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let n = Darwin.send(fd, raw.baseAddress! + offset, raw.count - offset, 0)
                if n <= 0 { return }
                offset += n
            }
        }
    }

    public func stop() {
        heartbeat?.stop()
        heartbeat = nil
        writeLock.lock()
        if fd >= 0 { Darwin.shutdown(fd, SHUT_RDWR) }
        writeLock.unlock()
        if let shell, shell.isRunning { shell.terminate() }
        shell = nil
        cleanUpStart()
    }

    /// Removes what only starting the server needed. Does nothing the second time.
    private func cleanUpStart() {
        guard port != 0 else { return }
        let (adb, serial, port, file) = (self.adb, self.serial, self.port, names.remoteFile)
        self.port = 0
        cleanUp = Task {
            try? await adb.removeForward(serial: serial, localPort: port)
            _ = try? await adb.adb(["-s", serial, "shell", "rm", "-f", file])
        }
    }

    /// Waits until the forward and the server file are gone. A program that exits right after
    /// its session needs this, or the file stays on the phone.
    public func finishCleanUp() async { await cleanUp?.value }

    private func startReader() {
        let socket = fd
        let thread = Thread { [weak self] in
            var buffer = [UInt8](repeating: 0, count: 65_536)
            var reason = "server closed the connection"
            while true {
                let n = Darwin.recv(socket, &buffer, buffer.count, 0)
                if n <= 0 { break }
                guard let self else { return }
                do {
                    for message in try self.parser.feed(Data(buffer[0..<n])) { self.onMessage?(message) }
                } catch {
                    reason = "\(error)"
                    break
                }
            }
            guard let self else { return }
            self.writeLock.lock()
            Darwin.close(socket)
            self.fd = -1
            self.writeLock.unlock()
            self.onClose?(reason)
        }
        thread.name = "scrcpy-control-reader"
        thread.start()
    }

    // MARK: - Sockets

    static func freeLoopbackPort() throws -> UInt16 {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ControlSessionError.socket("socket() failed: errno \(errno)") }
        defer { Darwin.close(fd) }
        var addr = loopback(port: 0)
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, len) == 0 && Darwin.getsockname(fd, $0, &len) == 0
            }
        }
        guard ok else { throw ControlSessionError.socket("bind failed: errno \(errno)") }
        return UInt16(bigEndian: addr.sin_port)
    }

    static func connectAndReadDummyByte(port: UInt16) throws -> Int32 {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ControlSessionError.socket("socket() failed: errno \(errno)") }
        var addr = loopback(port: port)
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        var byte: UInt8 = 0
        guard connected, Darwin.recv(fd, &byte, 1, 0) == 1 else {
            Darwin.close(fd)
            throw ControlSessionError.socket("server not listening yet on port \(port)")
        }
        return fd
    }

    private static func loopback(port: UInt16) -> sockaddr_in {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        return addr
    }
}
