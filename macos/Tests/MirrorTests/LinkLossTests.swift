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

    @Test("A session that is lost while another one resumes gets a search of its own")
    func secondLoss() async throws {
        let sessions = try await start(sessions: 2)
        await phone.change { $0.sendsKeyFrames = false }
        await sessions[0].dropConnections()
        // It has a new path and waits for a picture, and no search runs any more.
        #expect(await linkEventually { await sessions[0].next != nil })
        await phone.change { $0.sendsKeyFrames = true }
        await sessions[1].dropConnections()
        #expect(await linkEventually { await sessions[1].path != nil })
        #expect(await reaches(.live))
        #expect(await phone.held == Set(sessions.map(\.id)))
    }

    @Test("Giving up ends the lost session and leaves the healthy one")
    func givesUpOne() async throws {
        let sessions = try await start(sessions: 2)
        await phone.change { $0.openSessionFailure = Failure(code: .displayFailed, detail: "no") }
        await sessions[0].dropConnections()
        #expect(await reaches(.reconnecting))
        #expect(await linkEventually { clock.waits.contains(clock.now + PhoneLink.giveUpAfter) })
        clock.advance(PhoneLink.giveUpAfter)
        var last: LinkSession.Event?
        for await event in sessions[0].events { last = event }
        #expect(last == .ended(.lost))
        #expect(await reaches(.live))
        #expect(await sessions[1].path != nil)
        try await sessions[1].sendControl(Data([1]))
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
