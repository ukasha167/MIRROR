import Foundation
import Network
import Testing
@testable import MirrorLink

@Suite("TLS in Rust against Apple's", .timeLimit(.minutes(1)))
struct TLSSocketTests {
    private let mac: MacIdentity
    private let phone: MacIdentity
    private let clock = LinkTestClock()

    init() throws {
        mac = try MacIdentity()
        phone = try MacIdentity()
    }

    private func credentials() throws -> LinkCredentials {
        try LinkCredentials(identity: mac, phoneCertificate: phone.certificate, build: "test")
    }

    /// A phone that says Welcome and then reads only when the test does.
    private func openToSlowPhone() async throws -> (LinkConnection, LinkFakeSocket, LinkFakeListener) {
        let (sockets, feed) = AsyncStream<LinkFakeSocket>.makeStream()
        let listener = try await LinkFakeListener(identity: phone, mac: mac.certificate) { feed.yield($0) }
        let path = try #require(LinkPath(.lastAddress, host: "127.0.0.1", port: listener.port))
        async let opening = LinkConnection.open(path, credentials: credentials(), clock: clock)
        var waiting = sockets.makeAsyncIterator()
        let socket = try #require(await waiting.next())
        _ = try await socket.next()
        await socket.open(.control)
        socket.send(Welcome(major: LinkVersion.major, minor: LinkVersion.minor, build: "fake", model: "Fake", heldSessions: 0))
        return (try await opening, socket, listener)
    }

    @Test("A phone that does not read: sending never waits, and everything arrives in order later")
    func fullNetwork() async throws {
        let (connection, socket, listener) = try await openToSlowPhone()
        let messages = (0..<60).map { ScrcpyControl(message: Data(repeating: UInt8($0), count: 50_000)) }
        let start = ContinuousClock.now
        for message in messages { try connection.send(message) }
        #expect(ContinuousClock.now - start < .seconds(1))
        for message in messages { #expect(try await socket.next() == .scrcpyControl(message)) }
        // The queue is empty again, so a small message goes straight through.
        try connection.send(Ping(sequence: 7, macTimeUs: 1))
        #expect(try await socket.next() == .ping(Ping(sequence: 7, macTimeUs: 1)))
        connection.close()
        await listener.stop()
    }

    @Test("More than 4 MiB that nobody reads ends the connection")
    func queueFull() async throws {
        let (connection, socket, listener) = try await openToSlowPhone()
        #expect(throws: LinkFailure.sendQueueFull(TLSSocket.sendLimit)) {
            for _ in 0..<400 { try connection.send(ScrcpyControl(message: Data(count: 50_000))) }
        }
        await #expect(throws: LinkFailure.cancelled) { try await connection.next() }
        socket.close()
        await listener.stop()
    }

    @Test("The last message arrives before the connection ends")
    func lastMessage() async throws {
        let (connection, socket, listener) = try await openToSlowPhone()
        let last = CloseSession(session: UUID())
        connection.close(after: last)
        #expect(try await socket.next() == .closeSession(last))
        #expect(try await socket.next() == nil)
        await listener.stop()
    }

    @Test("Cancelling ends the wait for an address that does not answer")
    func cancelConnect() async throws {
        let full = try FullListener()
        let path = try #require(LinkPath(.lastAddress, host: "127.0.0.1", port: full.port))
        let credentials = try credentials()
        let opening = Task { try await LinkConnection.open(path, credentials: credentials, clock: clock) }
        try await Task.sleep(for: .milliseconds(100))
        let start = ContinuousClock.now
        opening.cancel()
        await #expect(throws: LinkFailure.cancelled) { try await opening.value }
        #expect(ContinuousClock.now - start < .seconds(1))
    }

    @Test("A certificate that is none, and an address that is a name")
    func badInput() async throws {
        let broken = try JSONDecoder().decode(MacIdentity.self, from: JSONEncoder().encode(
            ["privateKey": mac.privateKey, "certificate": Data([1, 2, 3])]
        ))
        let listener = try await LinkFakeListener(identity: phone, mac: mac.certificate) { _ in }
        let path = try #require(LinkPath(.lastAddress, host: "127.0.0.1", port: listener.port))
        let bad = try LinkCredentials(identity: broken, phoneCertificate: phone.certificate, build: "test")
        await #expect { _ = try await LinkConnection.open(path, credentials: bad, clock: clock) } throws: {
            if case .badMacIdentity? = $0 as? LinkFailure { true } else { false }
        }
        await listener.stop()
        let name = try #require(LinkPath(.lastAddress, host: "phone.example", port: 1))
        await #expect { _ = try await LinkConnection.open(name, credentials: credentials(), clock: clock) } throws: {
            if case .unreachable? = $0 as? LinkFailure { true } else { false }
        }
    }
}

/// A port whose queue of new connections is full, so the next one gets no answer, like a phone that is away.
private final class FullListener {
    let port: UInt16
    private var sockets: [Int32] = []

    init() throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        sockets = [listener]
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(address.sin_len)
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = bind(listener, $0, size)
                _ = listen(listener, 1)
                _ = getsockname(listener, $0, &size)
            }
        }
        port = UInt16(bigEndian: address.sin_port)
        for _ in 0..<8 {
            let client = socket(AF_INET, SOCK_STREAM, 0)
            _ = fcntl(client, F_SETFL, O_NONBLOCK)
            withUnsafePointer(to: address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = connect(client, $0, size) }
            }
            sockets.append(client)
        }
    }

    deinit { sockets.forEach { close($0) } }
}
