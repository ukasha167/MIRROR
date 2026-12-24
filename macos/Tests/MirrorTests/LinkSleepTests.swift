import AppKit
import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// The Mac sleeps when a test says so.
final class LinkTestSleep: MacSleep {
    private let (events, feed) = AsyncStream<(MacSleepEvent, CheckedContinuation<Void, Never>)>.makeStream()

    /// Returns when the link has done what it wants to do.
    func send(_ event: MacSleepEvent) async {
        await withCheckedContinuation { _ = feed.yield((event, $0)) }
    }

    func watch(_ changed: @escaping @Sendable (MacSleepEvent) async -> Void) async {
        for await (event, done) in events {
            await changed(event)
            done.resume()
        }
    }
}

@Suite("The link while the Mac sleeps", .timeLimit(.minutes(1)))
struct LinkSleepTests {
    private let clock = LinkTestClock()
    private let mac = LinkTestSleep()
    private let trigger = LinkTestTrigger()
    private let phone: LinkFakePhone
    private let wifi = LinkTestFinder(.lastAddress)
    private let link: PhoneLink

    init() async throws {
        let identity = try MacIdentity()
        phone = try LinkFakePhone(mac: identity)
        let store = MemoryPairingStore(identity: identity, phone: PairedPhone(
            serial: "SER1", model: "", certificate: phone.identity.certificate, port: 1))
        link = PhoneLink(store: store, finders: [wifi], triggers: [trigger], sleep: mac, build: "test", clock: clock)
        wifi.paths.value = [try await phone.addPath()]
        try await link.start()
        #expect(await reaches(.ready))
    }

    private func reaches(_ state: LinkState) async -> Bool { await linkEventually { await link.state == state } }

    @Test("Sleep closes the connections and keeps the session. Nothing connects before the Mac wakes")
    func sleeps() async throws {
        let session = try await link.openSession(.test(), sink: LinkTestSink())
        await mac.send(.willSleep)
        #expect(await linkEventually { await phone.openConnections == 0 })
        #expect(await phone.held == [session.id])
        let accepted = await phone.accepted
        trigger.fire()
        await #expect(throws: LinkFailure.self) { try await link.openSession(.test(), sink: LinkTestSink()) }
        #expect(await reaches(.reconnecting))
        clock.advance(.seconds(600))
        try await Task.sleep(for: .milliseconds(30))
        #expect(await phone.accepted == accepted)
        #expect(await link.state == .reconnecting)

        await mac.send(.didWake)
        #expect(await reaches(.live))
        #expect(await phone.held == [session.id])
        #expect(await session.path != nil)
    }

    @Test("A session that was lost before the Mac slept gets its full 70 s after it wakes")
    func limitStartsAgain() async throws {
        let session = try await link.openSession(.test(), sink: LinkTestSink())
        let paths = wifi.paths.value
        wifi.paths.value = []
        await phone.cut()
        #expect(await reaches(.reconnecting))
        await mac.send(.willSleep)
        clock.advance(.seconds(100))
        await mac.send(.didWake)
        #expect(await linkEventually { clock.waits.contains(clock.now + PhoneLink.giveUpAfter) })
        clock.advance(.seconds(60))
        #expect(await link.state == .reconnecting)
        wifi.paths.value = paths
        trigger.fire()
        #expect(await reaches(.live))
        #expect(await session.path != nil)
    }

    @Test("A phone that was away is looked for when the Mac wakes")
    func searchesOnWake() async throws {
        let paths = wifi.paths.value
        wifi.paths.value = []
        await phone.cut()
        #expect(await reaches(.away))
        await mac.send(.willSleep)
        wifi.paths.value = paths
        await mac.send(.didWake)
        #expect(await reaches(.ready))
        await mac.send(.willSleep)
        #expect(await linkEventually { await phone.openConnections == 0 })
        await mac.send(.didWake)
        #expect(await linkEventually { await phone.openConnections == 1 })
    }

    @Test("NSWorkspace's sleep notice returns only after the link is done")
    func workspace() async throws {
        let center = NotificationCenter()
        let events = LinkBox<[MacSleepEvent]>([])
        let watching = Task {
            await WorkspaceSleep(center: center).watch { event in
                try? await Task.sleep(for: .milliseconds(20))
                events.edit { $0.append(event) }
            }
        }
        #expect(await linkEventually {
            center.post(name: NSWorkspace.willSleepNotification, object: nil)
            // On a busy Mac the notice may give up waiting, and this sends another.
            return events.value.first == .willSleep
        })
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        #expect(await linkEventually { events.value.last == .didWake })
        watching.cancel()
        await watching.value
    }
}
