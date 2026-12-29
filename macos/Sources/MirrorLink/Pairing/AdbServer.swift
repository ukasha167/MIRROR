import Foundation
import Network

/// Talks to the adb server on this Mac over its socket, without starting an `adb` process for each
/// call. `track-devices` has no other form that does not poll.
public struct AdbServer: AdbBridge {
    private static let limit = Duration.seconds(20)

    private let endpoint: NWEndpoint
    private let clock: any LinkClock
    private let startServer: @Sendable () async throws -> Void

    /// `startServer` runs when nothing listens on `port`: `adb start-server` with the app's own adb.
    public init(port: UInt16 = 5037, clock: any LinkClock = SystemLinkClock(), startServer: @escaping @Sendable () async throws -> Void) {
        endpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port) ?? 5037)
        self.clock = clock
        self.startServer = startServer
    }

    public func phones() -> AsyncThrowingStream<[AttachedPhone], any Error> {
        follow("host:track-devices-l") { _, text in AttachedPhone.list(text) }
    }

    public func push(_ content: Data, to path: String, serial: String) async throws {
        try await onPhone(serial, "sync:") { socket in
            try socket.writeSync("SEND", Data("\(path),\(0o100600)".utf8))
            for start in stride(from: 0, to: content.count, by: AdbServerSocket.largestSyncChunk) {
                try socket.writeSync("DATA", content.dropFirst(start).prefix(AdbServerSocket.largestSyncChunk))
            }
            try socket.writeSyncDone(modified: UInt32(clamping: Int(Date().timeIntervalSince1970)))
            try await socket.readSyncResult()
        }
    }

    public func run(_ command: String, serial: String) async throws -> String {
        try await onPhone(serial, "exec:\(command)") { try await $0.readToEnd() }
    }

    public func forward(to port: UInt16, serial: String) async throws -> UInt16 {
        // Each line: serial, local socket, remote socket. An old line of ours can remain after a crash.
        let list = try await call { socket in
            try await socket.ask("host-serial:\(serial):list-forward")
            return try await socket.readText()
        }
        for line in list.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ")
            if fields.count == 3, fields[0] == serial, fields[2] == "tcp:\(port)", fields[1].hasPrefix("tcp:"),
               let local = UInt16(fields[1].dropFirst(4)) { return local }
        }
        let answer = try await call { socket in
            try await socket.ask("host-serial:\(serial):forward:tcp:0;tcp:\(port)")
            try await socket.readStatus()
            return try await socket.readText()
        }
        guard let local = UInt16(answer), local != 0 else {
            throw PairingFailure.adb("the forward returned \"\(answer.prefix(50))\" in place of a port")
        }
        return local
    }

    public func removeForward(_ localPort: UInt16, serial: String) async throws {
        try await call { socket in
            try await socket.ask("host-serial:\(serial):killforward:tcp:\(localPort)")
            try await socket.readStatus()
        }
    }

    func follow<Value: Sendable>(
        _ request: String, _ read: @escaping @Sendable (AdbServer, String) async throws -> Value
    ) -> AsyncThrowingStream<Value, any Error> {
        AsyncThrowingStream { feed in
            let task = Task {
                do {
                    let socket = try await connect()
                    try await socket.ask(request)
                    while !Task.isCancelled { feed.yield(try await read(self, try await socket.readText())) }
                    feed.finish()
                } catch {
                    feed.finish(throwing: error)
                }
            }
            feed.onTermination = { _ in task.cancel() }
        }
    }

    private func onPhone<Value: Sendable>(
        _ serial: String, _ service: String, _ work: @escaping @Sendable (AdbServerSocket) async throws -> Value
    ) async throws -> Value {
        try await call { socket in
            try await socket.ask("host:transport:\(serial)")
            try await socket.ask(service)
            return try await work(socket)
        }
    }

    /// One connection for each call, as adb's protocol wants.
    func call<Value: Sendable>(_ work: @escaping @Sendable (AdbServerSocket) async throws -> Value) async throws -> Value {
        try await withDeadline(Self.limit, clock, else: .silent(waitingFor: "an answer from adb", after: Self.limit)) {
            try await work(connect())
        }
    }

    func connect() async throws -> AdbServerSocket {
        do {
            return try await AdbServerSocket(endpoint)
        } catch LinkFailure.refused {
            try await startServer()
            return try await AdbServerSocket(endpoint)
        }
    }
}
