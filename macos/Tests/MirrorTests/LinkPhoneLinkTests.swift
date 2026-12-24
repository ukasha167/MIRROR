import Foundation
import Testing
@testable import MirrorLink

/// Fires when a test says that a network or a cable came.
final class LinkTestTrigger: LinkTrigger {
    private let (events, feed) = AsyncStream<Void>.makeStream()

    func fire() { feed.yield() }

    func watch(_ changed: @escaping @Sendable () async -> Void) async {
        for await _ in events { await changed() }
    }
}

@Suite("Phone link on a fake phone", .timeLimit(.minutes(1)))
struct LinkPhoneLinkTests {
    private let clock = LinkTestClock()
    private let sink = LinkTestSink()
    private let trigger = LinkTestTrigger()
    private let phone: LinkFakePhone
    private let store: MemoryPairingStore
    private let wifi = LinkTestFinder(.lastAddress)
    private let usb = LinkTestFinder(.usb)
    private let link: PhoneLink
    private let states = LinkBox<[LinkState]>([])

    init() throws {
        let mac = try MacIdentity()
        phone = try LinkFakePhone(mac: mac, quiet: true)
        store = MemoryPairingStore(identity: mac, phone: PairedPhone(
            serial: "SER1", model: "", certificate: phone.identity.certificate, port: 1
        ))
        link = PhoneLink(store: store, finders: [wifi, usb], triggers: [trigger], build: "test", clock: clock)
        let (stream, states) = (link.states, states)
        Task { for await state in stream { states.edit { $0.append(state) } } }
    }

    private func reaches(_ expected: [LinkState]) async -> Bool {
        let done = await linkEventually { states.value == expected }
        if !done { Issue.record("states: \(states.value), expected: \(expected)") }
        return done
    }

    /// Starts with Wi-Fi in reach and one open session.
    private func startLive() async throws -> LinkSession {
        wifi.paths.value = [try await phone.addPath()]
        try await link.start()
        let session = try await link.openSession(.test(), sink: sink)
        #expect(await reaches([.notSetUp, .away, .ready, .live]))
        return session
    }

    @Test("Not paired: nothing is tried")
    func notPaired() async throws {
        let link = PhoneLink(store: MemoryPairingStore(), finders: [wifi], triggers: [], build: "test", clock: clock)
        try await link.start()
        #expect(await link.state == .notSetUp)
        await #expect(throws: LinkFailure.notPaired) { try await link.openSession(.test(), sink: sink) }
    }

    @Test("Away until a network brings the phone, then ready, and the phone is remembered")
    func away() async throws {
        try await link.start()
        #expect(await linkEventually { await link.lastFailure != nil })
        #expect(await link.state == .away)
        await #expect(throws: LinkFailure.notConnected) { try await link.openSession(.test(), sink: sink) }
        wifi.paths.value = [try await phone.addPath()]
        trigger.fire()
        #expect(await reaches([.notSetUp, .away, .ready]))
        #expect(await linkEventually { await store.phone()?.lastSeen != nil })
        let saved = try #require(await store.phone())
        #expect(saved.addresses == ["127.0.0.1"] && saved.port == 47113 && saved.model == "Fake")
        #expect(await phone.openConnections == 1)
        // The helper stops.
        wifi.paths.value = []
        await phone.cut()
        #expect(await reaches([.notSetUp, .away, .ready, .away]))
    }

    @Test("The size of the phone's screen is remembered, and one that no phone has is not")
    func screen() async throws {
        await phone.change { $0.afterWelcome = try! PhoneScreen(width: 1440, height: 3120, dpi: 0).frame() + PhoneScreen(width: 1080, height: 2340, dpi: 420).frame() }
        wifi.paths.value = [try await phone.addPath()]
        try await link.start()
        #expect(await linkEventually { await store.phone()?.screen != nil })
        let screen = try #require(await link.phone?.screen)
        #expect(Int(screen.width) == 411 && Int(screen.height) == 891)
        // Whoever draws windows hears of it.
        #expect(await reaches([.notSetUp, .away, .ready, .ready]))
        for (width, height, dpi) in [(0, 0, 160), (100, 100, 1000), (8000, 8000, 160)] as [(UInt16, UInt16, UInt16)] {
            #expect(ScreenSize(PhoneScreen(width: width, height: height, dpi: dpi)) == nil)
        }
    }

    @Test("Live, ready again after the window closes, and no ping without a session")
    func closing() async throws {
        let session = try await startLive()
        await session.close()
        #expect(await reaches([.notSetUp, .away, .ready, .live, .ready]))
        #expect(await linkEventually { await phone.openConnections == 1 })
        let count = await phone.received.count
        clock.advance(.seconds(10))
        try await Task.sleep(for: .milliseconds(20))
        #expect(await phone.received.count == count)
        #expect(clock.waits.isEmpty)
    }

    @Test("Silence: weak, reconnecting, and live again when the same path recovers")
    func recovery() async throws {
        let session = try await startLive()
        let path = try #require(wifi.paths.value.first)
        #expect(await linkEventually { await session.roundTrip != nil })
        await phone.silence(path)
        wifi.paths.value = []
        clock.advance(.milliseconds(500))
        #expect(await linkEventually { clock.waits.contains(clock.now + .milliseconds(500)) })
        clock.advance(.milliseconds(700))
        #expect(await reaches([.notSetUp, .away, .ready, .live, .weak]))
        clock.advance(.milliseconds(800))
        #expect(await reaches([.notSetUp, .away, .ready, .live, .weak, .reconnecting]))
        await phone.unsilence(path)
        await phone.sendFrame()
        #expect(await reaches([.notSetUp, .away, .ready, .live, .weak, .reconnecting, .live]))
    }

    @Test("The network goes and comes back: the session resumes with the same id")
    func resumes() async throws {
        let session = try await startLive()
        let paths = wifi.paths.value
        wifi.paths.value = []
        await phone.cut()
        #expect(await reaches([.notSetUp, .away, .ready, .live, .reconnecting]))
        // Several searches fail. Each one waits a moment before the next.
        for _ in 0..<3 {
            #expect(await linkEventually { clock.waits.contains(clock.now + PhoneLink.reconnectPause) })
            clock.advance(PhoneLink.reconnectPause)
        }
        wifi.paths.value = paths
        trigger.fire()
        #expect(await reaches([.notSetUp, .away, .ready, .live, .reconnecting, .live]))
        #expect(await phone.held == [session.id])
        #expect(sink.pictures == ["config", "key 1", "config", "key 2"])
        #expect(await linkEventually { await phone.openConnections == 3 })
    }

    @Test("A cable during a session: the picture moves to it without a state change")
    func cable() async throws {
        let session = try await startLive()
        usb.paths.value = [try await phone.addPath(.usb)]
        trigger.fire()
        #expect(await linkEventually { await session.path?.kind == .usb })
        #expect(sink.pictures == ["config", "key 1", "config", "key 2"])
        #expect(states.value == [.notSetUp, .away, .ready, .live])
        #expect(await linkEventually { await phone.openConnections == 3 })
        // The cable is pulled. Wi-Fi is still there.
        usb.paths.value = []
        await phone.cut()
        #expect(await reaches([.notSetUp, .away, .ready, .live, .reconnecting, .live]))
        #expect(await session.path?.kind == .lastAddress)
    }
}

extension LinkPhoneLinkTests {
    @Test("The phone stays away: the session ends after 70 s")
    func givesUp() async throws {
        let session = try await startLive()
        wifi.paths.value = []
        await phone.cut()
        #expect(await reaches([.notSetUp, .away, .ready, .live, .reconnecting]))
        #expect(await linkEventually { clock.waits.contains(clock.now + PhoneLink.giveUpAfter) })
        clock.advance(PhoneLink.giveUpAfter)
        #expect(await reaches([.notSetUp, .away, .ready, .live, .reconnecting, .away]))
        var last: LinkSession.Event?
        for await event in session.events { last = event }
        #expect(last == .ended(.lost))
        #expect(await linkEventually { clock.waits.isEmpty })
    }

    @Test("Two sessions: both resume, and the state is that of the worse one")
    func twoSessions() async throws {
        let first = try await startLive()
        let second = try await link.openSession(.test(), sink: LinkTestSink())
        #expect(first.id != second.id)
        await phone.cut()
        #expect(await reaches([.notSetUp, .away, .ready, .live, .reconnecting, .live]))
        #expect(await phone.held == [first.id, second.id])
        #expect(await linkEventually { await phone.openConnections == 5 })
        await first.close()
        await second.close()
        #expect(await reaches([.notSetUp, .away, .ready, .live, .reconnecting, .live, .ready]))
    }

    @Test("The phone refuses a session: the error comes back and the link stays ready")
    func refused() async throws {
        await phone.change { $0.openSessionFailure = Failure(code: .displayFailed, detail: "no") }
        wifi.paths.value = [try await phone.addPath()]
        try await link.start()
        await #expect(throws: LinkFailure.phone(.displayFailed, "no")) { try await link.openSession(.test(), sink: sink) }
        #expect(await link.state == .ready)
        #expect(await linkEventually { await phone.openConnections == 1 })
    }

    @Test("Forgetting and stopping close everything")
    func forget() async throws {
        _ = try await startLive()
        try await link.forget()
        #expect(await reaches([.notSetUp, .away, .ready, .live, .notSetUp]))
        #expect(await linkEventually { await phone.openConnections == 0 })
        #expect(await phone.held.isEmpty)
        #expect(await store.phone() == nil)
        await link.stop()
        #expect(await linkEventually { clock.waits.isEmpty })
    }

    @Test("Stopping during a search leaves no connection")
    func stopInSearch() async throws {
        await phone.change { $0.answersHello = false }
        wifi.paths.value = [try await phone.addPath()]
        try await link.start()
        #expect(await linkEventually { await phone.received.count == 1 })
        await link.stop()
        #expect(await linkEventually { let open = await phone.openConnections; return open == 0 && clock.waits.isEmpty })
    }
}
