import Foundation
import Network
import os

/// One TLS connection to the helper, for one channel. It exists only after `Hello` and `Welcome`.
///
/// One task reads with `next()`. Any code may call `send`: messages leave in the order of the calls.
public actor LinkConnection {
    public static let answerLimit = Duration.seconds(5)
    /// More than any burst of input. A connection that reaches it is dead.
    static let sendLimit = 4 * 1024 * 1024
    private static let chunkSize = 256 * 1024

    public nonisolated let path: LinkPath
    public nonisolated let channel: Channel
    public nonisolated let welcome: Welcome
    private nonisolated let socket: LinkSocket
    private var reader: FrameReader
    private var chunk: Data

    /// Connects, checks both certificates and exchanges `Hello` and `Welcome`. Cancelling the task
    /// closes the connection.
    public static func open(
        _ path: LinkPath, _ channel: Channel = .control, session: UUID? = nil,
        credentials: LinkCredentials, clock: any LinkClock, limit: Duration = answerLimit
    ) async throws(LinkFailure) -> LinkConnection {
        let socket = LinkSocket(path, credentials: credentials)
        do {
            return try await withDeadline(limit, clock, else: .silent(waitingFor: "an answer from \(path)", after: limit)) {
                try await socket.connect()
                let hello = Hello(
                    major: LinkVersion.major, minor: LinkVersion.minor, channel: channel,
                    session: session ?? noSession, build: credentials.build
                )
                try socket.send(hello.frame())
                return try await LinkConnection(socket, path, channel)
            }
        } catch {
            socket.close()
            throw LinkFailure(error)
        }
    }

    private static let noSession = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    /// Reads `Welcome`.
    private init(_ socket: LinkSocket, _ path: LinkPath, _ channel: Channel) async throws {
        var reader = FrameReader(from: .phone)
        var chunk = Data()
        let first = try await Self.read(&reader, &chunk, socket, waitingFor: "Welcome")
        switch first {
        case .welcome(let welcome) where welcome.major == LinkVersion.major:
            self.welcome = welcome
        case .welcome(let welcome):
            throw LinkFailure.versionMismatch(phone: "\(welcome.major).\(welcome.minor)", mac: LinkVersion.major)
        case .failure(let failure):
            throw Self.failure(failure)
        case let other?:
            throw LinkFailure.unexpected(other.payload.messageType, expected: "Welcome")
        case nil:
            throw LinkFailure.closed(waitingFor: "Welcome")
        }
        reader.open(channel)
        self.reader = reader
        self.chunk = chunk
        self.socket = socket
        self.path = path
        self.channel = channel
    }

    /// The next message, or nil when the phone closed the connection after a whole frame. The
    /// connection is closed after nil, after an error and when the task is cancelled.
    ///
    /// Only one task may read. Nothing is read from the network between two calls, so a slow
    /// reader slows the phone down instead of filling the Mac's memory.
    public func next() async throws(LinkFailure) -> LinkMessage? {
        do {
            // Copies, because an actor's own state cannot be lent across a suspension.
            var reader = reader, chunk = chunk
            self.chunk = Data()
            let message = try await Self.read(&reader, &chunk, socket, waitingFor: "messages on \(self.channel)")
            self.reader = reader
            self.chunk = chunk
            switch message {
            case .welcome?: throw LinkFailure.unexpected(.welcome, expected: "one Welcome on each connection")
            case .failure(let failure)?: throw Self.failure(failure)
            case nil: socket.close()
            default: break
            }
            return message
        } catch {
            socket.close()
            throw LinkFailure(error)
        }
    }

    /// Refuses a message that the phone would skip without a word, because its helper is older.
    public nonisolated func send(_ message: some LinkPayload) throws(LinkFailure) {
        guard message.messageType.since <= welcome.minor else {
            throw .notSupported(message.messageType, phone: "\(welcome.major).\(welcome.minor)")
        }
        do {
            try socket.send(message.frame())
        } catch {
            throw LinkFailure(error)
        }
    }

    /// Closes at once. A second call does nothing.
    public nonisolated func close() {
        socket.close()
    }

    /// Sends `last` and what waits before it, then closes.
    nonisolated func close(after last: some LinkPayload) {
        try? send(last)
        socket.finish()
    }

    /// Where a task that calls `next` in a loop should run.
    nonisolated var executor: any TaskExecutor { socket.executor }

    /// The phone's address without a port, for the next time. Nil when there is none.
    nonisolated var remoteHost: String? { socket.remoteHost }

    private static func read(
        _ reader: inout FrameReader, _ chunk: inout Data, _ socket: LinkSocket,
        waitingFor: @autoclosure @escaping @Sendable () -> String
    ) async throws -> LinkMessage? {
        while true {
            if let message = try reader.next(from: &chunk) { return message }
            // One wake-up for the rest of a frame, however many packets it takes.
            let least = min(reader.missing, chunkSize)
            guard let more = try await socket.receive(atLeast: least, atMost: chunkSize, waitingFor: waitingFor()) else {
                try reader.finish()
                return nil
            }
            chunk = more
        }
    }

    private static func failure(_ message: Failure) -> LinkFailure {
        message.code == .unsupportedVersion
            ? .versionMismatch(phone: message.detail, mac: LinkVersion.major)
            : .phone(message.code, message.detail)
    }
}

extension LinkPayload {
    var messageType: LinkMessageType { Self.type }
}
