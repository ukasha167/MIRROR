import Foundation
import Testing
@testable import MirrorLink

@Suite("Link connection over real TLS", .timeLimit(.minutes(1)))
struct LinkConnectionTests {
    private let clock = LinkTestClock()
    private let mac: MacIdentity
    private let phone: LinkFakePhone

    init() throws {
        mac = try MacIdentity()
        phone = try LinkFakePhone(mac: mac, quiet: true)
    }

    private func open(_ path: LinkPath, _ credentials: LinkCredentials? = nil) async throws(LinkFailure) -> LinkConnection {
        guard let credentials = try? credentials ?? phone.credentials() else { throw .badMacIdentity("test") }
        return try await LinkConnection.open(path, credentials: credentials, clock: clock)
    }

    private func failure(_ path: LinkPath, _ credentials: LinkCredentials? = nil) async -> LinkFailure? {
        do {
            _ = try await open(path, credentials)
            return nil
        } catch {
            return error
        }
    }

    @Test("Hello and Welcome, then messages in the order they were sent")
    func hello() async throws {
        let connection = try await open(phone.addPath())
        #expect(connection.welcome.model == "Fake")
        for number in 0..<200 { try connection.send(Ping(sequence: UInt32(number), macTimeUs: 1)) }
        for number in 0..<200 {
            #expect(try await connection.next() == .pong(Pong(sequence: UInt32(number), macTimeUs: 1, phoneTimeUs: 1)))
        }
        guard case .hello(let hello)? = await phone.received.first else { Issue.record("no Hello"); return }
        #expect(hello.channel == .control && hello.build == "test")
        #expect(hello.session.uuidString == "00000000-0000-0000-0000-000000000000")
        await phone.stop()
        #expect(try await connection.next() == nil)
    }

    @Test("A phone with another certificate is refused before Hello")
    func wrongPhone() async throws {
        let stranger = try MacIdentity()
        let path = try await phone.addPath()
        #expect(await failure(path, try phone.credentials(phone: stranger.certificate)) == .wrongPhoneCertificate(
            expected: shortFingerprint(stranger.certificate), actual: shortFingerprint(phone.identity.certificate)
        ))
        #expect(await phone.received.isEmpty)
    }

    @Test("The phone refuses a Mac with another certificate")
    func wrongMac() async throws {
        let error = await failure(try await phone.addPath(), try phone.credentials(mac: MacIdentity()))
        guard case .macCertificateRefused? = error else { Issue.record("got \(String(describing: error))"); return }
        #expect(await phone.received.isEmpty)
    }

    @Test("Nothing listens")
    func refused() async throws {
        let path = try await phone.addPath()
        await phone.stop()
        let error = await failure(path)
        guard case .refused? = error else { Issue.record("got \(String(describing: error))"); return }
    }

    @Test("Another major version", arguments: [true, false])
    func version(inWelcome: Bool) async throws {
        let path = try await phone.addPath()
        let answer = Failure(code: .unsupportedVersion, detail: "9.0")
        await phone.change {
            $0.major = 9
            $0.minor = 0
            if !inWelcome { $0.insteadOfWelcome = try? answer.frame() }
        }
        #expect(await failure(path) == .versionMismatch(phone: "9.0", mac: 1))
    }

    @Test("A phone that takes the connection and stays silent")
    func silent() async throws {
        let path = try await phone.addPath()
        await phone.change { $0.answersHello = false }
        async let result = failure(path)
        #expect(await linkEventually { await !phone.received.isEmpty })
        clock.advance(LinkConnection.answerLimit)
        #expect(await result == .silent(waitingFor: "an answer from \(path)", after: .seconds(5)))
        #expect(await linkEventually { await phone.openConnections == 0 })
    }

    @Test("A second Welcome ends the connection")
    func secondWelcome() async throws {
        let path = try await phone.addPath()
        await phone.change { $0.afterWelcome = Golden.frame(.welcome) }
        let connection = try await open(path)
        await #expect(throws: LinkFailure.unexpected(.welcome, expected: "one Welcome on each connection")) {
            try await connection.next()
        }
        #expect(await linkEventually { await phone.openConnections == 0 })
    }

    @Test("Failure in place of Welcome")
    func phoneFailure() async throws {
        let path = try await phone.addPath()
        await phone.change { $0.insteadOfWelcome = try? Failure(code: .helperStopping, detail: "bye").frame() }
        #expect(await failure(path) == .phone(.helperStopping, "bye"))
    }

    @Test("A message before Welcome, and a frame that is cut off")
    func broken() async throws {
        let path = try await phone.addPath()
        await phone.change { $0.insteadOfWelcome = Golden.frame(.pong) }
        #expect(await failure(path) == .malformed(.wrongChannel(.pong, open: nil)))
        await phone.change {
            $0.insteadOfWelcome = nil
            $0.afterWelcome = Golden.frame(.pong).prefix(20)
        }
        let connection = try await open(path)
        let message = Task { try await connection.next() }
        await phone.cut(politely: true)
        await #expect(throws: LinkFailure.malformed(.closedInsideFrame(expected: 20, actual: 12))) { try await message.value }
    }

    @Test("A small message, one larger than a read, and a small one again")
    func sizes() async throws {
        let path = try await phone.addPath()
        let large = ScrcpyDevice(message: Data((0..<700_000).map { UInt8(truncatingIfNeeded: $0 &* 31) }))
        let frame = try large.frame()
        await phone.change { $0.afterWelcome = Golden.frame(.pong) + frame + Golden.frame(.pong) }
        let connection = try await open(path)
        let pong = try readOne(.pong)
        #expect(try await connection.next() == pong)
        #expect(try await connection.next() == .scrcpyDevice(large))
        #expect(try await connection.next() == pong)
    }

    @Test("A connection that breaks off is closed, not a TLS error")
    func breaksOff() async throws {
        let connection = try await open(phone.addPath())
        await phone.cut()
        await #expect(throws: LinkFailure.closed(waitingFor: "messages on control")) { try await connection.next() }
    }

    @Test("Cancelling a reader closes the connection")
    func cancel() async throws {
        let connection = try await open(phone.addPath())
        let reading = Task { try await connection.next() }
        reading.cancel()
        await #expect(throws: LinkFailure.cancelled) { try await reading.value }
        #expect(await linkEventually { await phone.openConnections == 0 })
    }
}

extension LinkConnectionTests {
    @Test("A client without a certificate gets no Welcome")
    func noCertificate() async throws {
        let path = try await phone.addPath()
        let answer = try await linkAnswerWithoutCertificate(port: path.port)
        #expect(answer.isEmpty)
        #expect(await phone.received.isEmpty)
    }
}
