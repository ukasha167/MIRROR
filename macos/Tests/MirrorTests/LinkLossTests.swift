import Foundation
import Testing
@testable import MirrorLink

/// Several sessions, and only some of them are lost.
@Suite("Phone link when sessions are lost", .timeLimit(.minutes(1)))
struct LinkLossTests {
    private let clock = LinkTestClock()
    private let phone: LinkFakePhone
    private let wifi = LinkTestFinder(.lastAddress)
    private let link: PhoneLink

    init() throws {
        let mac = try MacIdentity()
        phone = try LinkFakePhone(mac: mac)
        let store = MemoryPairingStore(identity: mac, phone: PairedPhone(
            serial: "SER1", model: "", certificate: phone.identity.certificate, port: 1))
        link = PhoneLink(store: store, finders: [wifi], triggers: [], build: "test", clock: clock)
    }

    private func reaches(_ state: LinkState) async -> Bool { await linkEventually { await link.state == state } }

    private func start(sessions: Int) async throws -> [LinkSession] {
        wifi.paths.value = [try await phone.addPath()]
        try await link.start()
        var open: [LinkSession] = []
        for _ in 0..<sessions { open.append(try await link.openSession(.test(), sink: LinkTestSink())) }
        #expect(await reaches(.live))
        return open
    }

    @Test("The last window closes while another one fails to open: ready, not live")
    func failedOpening() async throws {
        let sessions = try await start(sessions: 1)
        await phone.change { $0.delay = .milliseconds(300) }
        let opening = Task { try await link.openSession(.test(), sink: LinkTestSink()) }
        #expect(await linkEventually { await phone.count(.hello) == 4 })
        await phone.change { $0.openSessionFailure = Failure(code: .displayFailed, detail: "no") }
        await sessions[0].close()
        await #expect(throws: LinkFailure.phone(.displayFailed, "no")) { try await opening.value }
        #expect(await reaches(.ready))
    }
}
