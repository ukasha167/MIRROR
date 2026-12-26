import Foundation

/// One TLS connection to the helper, for one channel. It exists only after `Hello` and `Welcome`.
///
/// It reads on a queue of its own, whose thread sleeps in the kernel until the phone sends
/// something. One caller at a time reads, with `next` or `readAll`. Any code may call `send`:
/// messages leave in the order of the calls.
public final class LinkConnection: Sendable {
    public static let answerLimit = Duration.seconds(5)

    public let path: LinkPath
    public let channel: Channel
    public let welcome: Welcome
    private let socket: TLSSocket
    private let queue: DispatchQueue
    private let source: Source

    /// Connects, checks both certificates and exchanges `Hello` and `Welcome`. Cancelling the task
    /// closes the connection.
    public static func open(
        _ path: LinkPath, _ channel: Channel = .control, session: UUID? = nil,
        credentials: LinkCredentials, clock: any LinkClock, limit: Duration = answerLimit
    ) async throws(LinkFailure) -> LinkConnection {
        let socket = TLSSocket(path.endpoint, credentials: credentials)
        let queue = DispatchQueue(label: "dev.mirror.link", qos: .userInteractive)
        let deadline = clock.now + limit
        let hello = Hello(
            major: LinkVersion.major, minor: LinkVersion.minor, channel: channel,
            session: session ?? noSession, build: credentials.build
        )
        do {
            return try await withDeadline(limit, clock, else: .silent(waitingFor: "an answer from \(path)", after: limit)) {
                try await wait(for: socket, on: queue) {
                    try socket.connect()
                    try socket.send(hello.frame())
                    return try LinkConnection(socket, queue, path, channel)
                }
            }
        } catch {
            socket.close()
            let failure = LinkFailure(error)
            // A search waits for this attempt, so the question gets only the time that is left.
            let left = min(deadline - clock.now, .seconds(1))
            if case .unreachable = failure, left > .zero, await LocalNetwork.isDenied(path.endpoint, within: left) {
                throw .localNetworkDenied
            }
            throw failure
        }
    }

    private static let noSession = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    /// Waits for `Welcome`.
    private init(_ socket: TLSSocket, _ queue: DispatchQueue, _ path: LinkPath, _ channel: Channel) throws {
        let source = Source(socket)
        switch try source.next(waitingFor: "Welcome") {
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
        source.reader.open(channel)
        self.source = source
        self.socket = socket
        self.queue = queue
        self.path = path
        self.channel = channel
    }

    /// The next message, or nil when the phone closed the connection after a whole frame. The
    /// connection is closed after nil, after an error and when the task is cancelled.
    ///
    /// Nothing is read from the network between two calls, so a slow reader slows the phone down
    /// instead of filling the Mac's memory.
    public func next() async throws(LinkFailure) -> LinkMessage? {
        do {
            return try await Self.wait(for: socket, on: queue) { try self.read() }
        } catch {
            throw LinkFailure(error)
        }
    }

    /// Calls `each` for every message, on the thread where it arrived, and then `ended` with the
    /// reason, or nil when the phone closed the connection. For the picture and the sound: a task
    /// for each message costs more than its decryption. An error of `each` closes the connection.
    func readAll(
        _ each: @escaping @Sendable (LinkMessage) throws(LinkFailure) -> Void, ended: @escaping @Sendable (LinkFailure?) -> Void
    ) {
        queue.async { [self] in
            do {
                // The queue empties its pool only when this block ends.
                while try autoreleasepool(invoking: {
                    guard let message = try read() else { return false }
                    try each(message)
                    return true
                }) {}
                ended(nil)
            } catch {
                close()
                ended(LinkFailure(error))
            }
        }
    }

    /// Refuses a message that the phone would skip without a word, because its helper is older.
    public func send(_ message: some LinkPayload) throws(LinkFailure) {
        guard message.messageType.since <= welcome.minor else {
            throw .notSupported(message.messageType, phone: "\(welcome.major).\(welcome.minor)")
        }
        do {
            try socket.send(message.frame())
        } catch {
            throw LinkFailure(error)
        }
    }

    /// Sends a message that may be larger than what `send` may queue, and returns when the network has taken it. The
    /// wait is on `queue`, one call at a time. Bytes go out at `rate` per second or less, and `sign` runs after each
    /// part. Cancelling the task closes the connection.
    func sendAll(
        _ message: some LinkPayload, on queue: DispatchQueue, rate: @escaping @Sendable () -> Int?, sign: @escaping @Sendable () -> Void
    ) async throws {
        try await Self.wait(for: socket, on: queue) { [socket] in
            var pacer = Pacer()
            try socket.sendAll(try message.frame()) { sent in
                pacer.sent(sent)
                if sent > 0 { sign() }
                pacer.wait(rate: rate())
            }
        }
    }

    /// Closes at once. A second call does nothing.
    public func close() {
        socket.close()
    }

    /// Sends `last` and what waits before it, then closes.
    func close(after last: some LinkPayload) {
        try? send(last)
        socket.finish()
    }

    /// The phone's address without a port, for the next time. Nil when there is none.
    var remoteHost: String? {
        guard case .hostPort(let host, _) = path.endpoint else { return nil }
        return "\(host)"
    }

    /// Runs `work`, which waits for the network, on `queue`. Cancelling the task closes the socket,
    /// and that ends the wait.
    private static func wait<Value: Sendable>(
        for socket: TLSSocket, on queue: DispatchQueue, _ work: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                queue.async { done.resume(with: Result { try work() }) }
            }
        } onCancel: {
            socket.close()
        }
    }

    private func read() throws -> LinkMessage? {
        do {
            let message = try source.next(waitingFor: "messages on \(channel)")
            switch message {
            case .welcome?: throw LinkFailure.unexpected(.welcome, expected: "one Welcome on each connection")
            case .failure(let failure)?: throw Self.failure(failure)
            case nil: close()
            default: break
            }
            return message
        } catch {
            close()
            throw error
        }
    }

    private static func failure(_ message: Failure) -> LinkFailure {
        message.code == .unsupportedVersion
            ? .versionMismatch(phone: message.detail, mac: LinkVersion.major)
            : .phone(message.code, message.detail)
    }
}

extension LinkConnection {
    /// Makes messages of a socket's bytes. Only the connection's queue uses it, one block at a time.
    private final class Source: @unchecked Sendable {
        var reader = FrameReader(from: .phone)
        private let socket: TLSSocket

        init(_ socket: TLSSocket) { self.socket = socket }

        /// Waits for a message. Nil when the phone closed the connection after a whole frame.
        func next(waitingFor: @autoclosure () -> String) throws -> LinkMessage? {
            while true {
                // Exactly the rest of a header or a payload, so no byte is copied a second time.
                var bytes = try socket.read(reader.missing, waitingFor: waitingFor())
                if bytes.isEmpty {
                    try reader.finish()
                    return nil
                }
                if let message = try reader.next(from: &bytes) { return message }
            }
        }
    }
}

extension LinkPayload {
    var messageType: LinkMessageType { Self.type }
}
