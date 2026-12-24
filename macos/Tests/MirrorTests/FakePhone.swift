import Darwin
import Foundation
@testable import MirrorDesk

/// A phone made of a shell script and loopback sockets, so session tests need no hardware.
///
/// The script stands in for `adb`: it logs each call and keeps the list of port forwards in
/// `forwards/<port>`, as the adb server does. When a forward appears, this class listens on
/// that port and plays scrcpy-server: one dummy byte on the first connection, then a device
/// name and codec when `video` is on.
final class FakePhone: @unchecked Sendable {
    let dir: URL
    let video: Bool
    /// Sent on the video socket after the device name and codec.
    let stream: Data
    var adbPath: String { dir.appendingPathComponent("adb").path }
    var adb: AdbClient { AdbClient(adbPath: adbPath) }
    let server = ScrcpyServer(path: "/dev/null", version: "5.2")

    private let lock = NSLock()
    private var stopped = false
    private var clients: [[Int32]] = []
    private var bytes: [Int32: [UInt8]] = [:]

    init(video: Bool = false, stream: Data = Data()) throws {
        self.video = video
        self.stream = stream
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("mirror-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("forwards"), withIntermediateDirectories: true)
        try """
        #!/bin/sh
        cd '\(dir.path)' || exit 1
        echo "$*" >> log
        case "$*" in
          "forward --list") cat forwards/* 2>/dev/null; exit 0 ;;
          *" forward --remove tcp:"*) rm "forwards/${5#tcp:}" ;;
          *" forward tcp:"*)
            echo "$2 $4 $5" > "forwards/${4#tcp:}"
            # adb listens before it returns, so wait for this port's listener.
            for i in 1 2 3 4 5 6 7 8 9; do [ -e "ready-${4#tcp:}" ] && break; sleep 0.05; done ;;
          *CLASSPATH=*) exec sleep 60 ;;
        esac
        """.write(to: dir.appendingPathComponent("adb"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: adbPath)
        Thread { [self] in watchForwards() }.start()
    }

    /// Ends every thread and socket. Call at the end of each test.
    func shutDown() {
        lock.withLock { stopped = true }
        hangUp()
        try? FileManager.default.removeItem(at: dir)
    }

    /// Closes every connection the way a server that exits does.
    func hangUp() {
        let open = lock.withLock { clients.flatMap { $0 } }
        open.forEach { Darwin.shutdown($0, SHUT_RDWR) }
    }

    var calls: [String] {
        ((try? String(contentsOf: dir.appendingPathComponent("log"), encoding: .utf8)) ?? "")
            .split(whereSeparator: \.isNewline).map(String.init)
    }

    /// Lines `adb forward --list` prints now.
    var forwards: [String] {
        ports.compactMap { try? String(contentsOf: dir.appendingPathComponent("forwards/\($0)"), encoding: .utf8) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    func addForward(serial: String, port: Int, target: String) throws {
        try "\(serial) tcp:\(port) \(target)\n"
            .write(to: dir.appendingPathComponent("forwards/\(port)"), atomically: true, encoding: .utf8)
    }

    /// Bytes the Mac sent on the control socket, the last one each session opens.
    var controlBytes: [UInt8] {
        lock.withLock { clients.first?.last.flatMap { bytes[$0] } ?? [] }
    }

    private var ports: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("forwards").path)) ?? [])
            .filter { Int($0) != nil }
    }

    private func watchForwards() {
        var served = Set<String>()
        while !lock.withLock({ stopped }) {
            for port in ports where !served.contains(port) {
                served.insert(port)
                if let number = UInt16(port) { listen(on: number) }
            }
            usleep(10_000)
        }
    }

    private func listen(on port: UInt16) {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        guard bound, Darwin.listen(fd, 4) == 0 else { Darwin.close(fd); return }
        FileManager.default.createFile(atPath: dir.appendingPathComponent("ready-\(port)").path, contents: nil)
        let index = lock.withLock { clients.append([]); return clients.count - 1 }
        // Video sessions open two sockets here (the tests leave audio off), control sessions one.
        let wanted = video ? 2 : 1
        Thread { [self] in
            for number in 0..<wanted {
                let client = Darwin.accept(fd, nil, nil)
                guard client >= 0 else { break }
                var on: Int32 = 1
                setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
                lock.withLock { clients[index].append(client); bytes[client] = [] }
                if number == 0 { write(client, [0]) }
                Thread { [self] in read(client) }.start()
            }
            if video, let first = lock.withLock({ clients[index].first }) {
                // Sent once every socket is open, like the real server: name (64 bytes), codec.
                write(first, Array("Fake".utf8) + [UInt8](repeating: 0, count: 60) + Array("h265".utf8) + stream)
            }
            Darwin.close(fd)
        }.start()
    }

    private func write(_ fd: Int32, _ data: [UInt8]) { _ = Darwin.send(fd, data, data.count, 0) }

    private func read(_ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = Darwin.recv(fd, &buffer, buffer.count, 0)
            if n <= 0 { return }
            lock.withLock { bytes[fd, default: []] += buffer[0..<n] }
        }
    }
}

/// Polls until `condition` holds or `seconds` pass.
func eventually(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 20_000_000)
    }
    return condition()
}
