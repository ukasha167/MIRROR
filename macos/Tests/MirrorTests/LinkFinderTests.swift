import Foundation
import Network
import Testing
@testable import MirrorLink

/// Names the paths the test gives it, and then ends or stays.
struct LinkTestFinder: LinkFinder {
    let kind: LinkPath.Kind
    let paths: LinkBox<[LinkPath]>
    var stays = false
    var failure: LinkFailure?

    init(_ kind: LinkPath.Kind, _ paths: [LinkPath] = [], stays: Bool = false, failure: LinkFailure? = nil) {
        self.kind = kind
        self.paths = LinkBox(paths)
        self.stays = stays
        self.failure = failure
    }

    func paths(for phone: PairedPhone) -> AsyncThrowingStream<LinkPath, any Error> {
        AsyncThrowingStream { feed in
            paths.value.forEach { feed.yield($0) }
            if !stays { feed.finish(throwing: failure) }
        }
    }
}

@Suite("Link search", .timeLimit(.minutes(1)))
struct LinkSearchTests {
    private let clock = LinkTestClock()
    private let phone: LinkFakePhone
    private let paired: PairedPhone

    init() throws {
        phone = try LinkFakePhone(mac: MacIdentity(), quiet: true)
        paired = PairedPhone(serial: "SER1", model: "", certificate: phone.identity.certificate, port: 1)
    }

    private func search(_ finders: [any LinkFinder]) async throws -> Result<LinkConnection, LinkFailure> {
        await LinkSearch.run(finders, for: paired, credentials: try phone.credentials(), clock: clock, limit: .seconds(5))
    }

    @Test("Several finders answer at once: one connection stays, a finder that never ends does not hold it up")
    func race() async throws {
        var finders: [any LinkFinder] = [LinkTestFinder(.bonjour, stays: true)]
        for kind in [LinkPath.Kind.usb, .lastAddress, .gateway] {
            finders.append(LinkTestFinder(kind, [try await phone.addPath(kind), try await phone.addPath(kind)]))
        }
        let winner = try await search(finders).get()
        #expect(await linkEventually { await phone.openConnections == 1 })
        try winner.send(Ping(sequence: 1, macTimeUs: 2))
        #expect(try await winner.next() == .pong(Pong(sequence: 1, macTimeUs: 2, phoneTimeUs: 1)))
    }

    @Test("A stranger and a silent phone do not win")
    func strangers() async throws {
        let stranger = try LinkFakePhone(mac: phone.mac, quiet: true), silent = try LinkFakePhone(mac: phone.mac, quiet: true)
        await silent.change { $0.answersHello = false }
        let real = try await phone.addPath(.lastAddress)
        let winner = try await search([
            LinkTestFinder(.gateway, [try await stranger.addPath(.gateway)]),
            LinkTestFinder(.bonjour, [try await silent.addPath(.bonjour)]),
            LinkTestFinder(.lastAddress, [real]),
        ]).get()
        #expect(winner.path == real)
        #expect(await linkEventually { await stranger.openConnections + silent.openConnections == 0 })
        #expect(await stranger.received.isEmpty)
    }

    @Test("When nobody answers, the most useful error comes back")
    func failures() async throws {
        let gone = try await phone.addPath()
        await phone.stop()
        guard case .failure(.refused) = try await search([LinkTestFinder(.lastAddress, [gone]), LinkTestFinder(.gateway)]) else {
            Issue.record("expected refused")
            return
        }
        let failure = PairingFailure.helper("no space left")
        guard case .failure(.helper(failure)) = try await search([
            LinkTestFinder(.lastAddress, [gone]), LinkTestFinder(.usb, failure: .helper(failure)),
        ]) else { Issue.record("expected the helper's error"); return }
        guard case .failure(.notConnected) = try await search([]) else { Issue.record("expected notConnected"); return }
    }

    @Test("A cancelled search leaves no connection")
    func cancelled() async throws {
        await phone.change { $0.answersHello = false }
        let finders = [LinkTestFinder(.usb, [try await phone.addPath(), try await phone.addPath()], stays: true)]
        let running = Task { try await search(finders) }
        #expect(await linkEventually { await phone.received.count == 2 })
        running.cancel()
        guard case .failure = try await running.value else { Issue.record("a cancelled search won"); return }
        #expect(await linkEventually { await phone.openConnections == 0 })
    }
}

@Suite("Link finders", .timeLimit(.minutes(1)))
struct LinkFinderTests {
    private let phone = PairedPhone(serial: "SER1", model: "", certificate: Data(), port: 47113, addresses: ["192.0.2.7", "", "fe80::1%lo0"])

    private func all(_ finder: any LinkFinder, _ phone: PairedPhone? = nil) async throws -> [LinkPath] {
        var paths: [LinkPath] = []
        for try await path in finder.paths(for: phone ?? self.phone) { paths.append(path) }
        return paths
    }

    @Test("Last addresses, with the phone's port")
    func addresses() async throws {
        #expect(try await all(LastAddressFinder()).map { "\($0.endpoint)" } == ["192.0.2.7:47113", "fe80::1%lo0.47113"])
    }

    @Test("The router of each interface, also behind a VPN")
    func gateways() async throws {
        let services: [String: [String: any Sendable]] = [
            "a": ["InterfaceName": "utun4", "Router": "10.8.0.1"],
            "b": ["InterfaceName": "en0", "Router": "192.0.2.1"],
            "c": ["InterfaceName": "en0", "Router": "192.0.2.1"],
            "d": ["InterfaceName": "en7", "Router": "198.51.100.1"],
            "e": ["InterfaceName": "en1"],
            "f": ["InterfaceName": "en1", "Router": "not an address"],
            "g": ["InterfaceName": "en1", "Router": "0.0.0.0"],
        ]
        #expect(GatewayFinder.gateways(in: services) == [
            .init(interface: "en0", address: "192.0.2.1"), .init(interface: "en7", address: "198.51.100.1"),
        ])
        // The path carries the interface. An interface that does not exist gives no path.
        let finder = GatewayFinder(services: { ["b": services["b"] ?? [:], "x": ["InterfaceName": "nope9", "Router": "192.0.2.1"]] })
        let paths = try await all(finder)
        #expect(paths.map { "\($0.endpoint)" } == ["192.0.2.1%en0:47113"])
    }

    @Test("Bonjour passes on what the browser finds")
    func bonjour() async throws {
        let service = NWEndpoint.service(name: "x", type: "_x._tcp", domain: "local", interface: nil)
        let finder = BonjourFinder { AsyncStream { $0.yield(service); $0.finish() } }
        #expect(try await all(finder) == [LinkPath(.bonjour, service)])
    }

    @Test("USB: attach and detach, one forward for each phone, none left at the end")
    func usb() async throws {
        let certificate = try MacIdentity().certificate
        let adb = LinkFakeAdb(answers: [LinkFakeAdb.answer(certificate)], localPort: 6001)
        var phone = phone
        phone.certificate = certificate
        let clock = LinkTestClock()
        let finder = UsbFinder(adb: adb, files: linkHelperFiles, clock: clock)
        let changes = LinkBox(0)
        #expect(try await all(finder, phone).isEmpty)

        let watching = Task { await finder.watch { changes.edit { $0 += 1 } } }
        await adb.show("SER1 offline usb:1\nSER1:5555 device")
        await adb.show("SER1 device usb:1\nSER1:5555 offline")
        #expect(await linkEventually { changes.value == 1 })
        for _ in 0..<2 {
            #expect(try await all(finder, phone) == [LinkPath(.usb, host: "127.0.0.1", port: 6001, helperPort: 47113)])
        }
        #expect(await adb.log == ["start", "forward 47113", "start"])
        phone.serial = "SER2"
        #expect(try await all(finder, phone).isEmpty)

        // The adb server restarts: a new list comes from the new server.
        await adb.dropServer()
        #expect(await linkEventually { !clock.waits.isEmpty })
        clock.advance(.seconds(1))
        #expect(await linkEventually { changes.value == 2 })
        phone.serial = "SER1"
        _ = try await all(finder, phone)
        watching.cancel()
        await watching.value
        #expect(await adb.forwards.isEmpty)
    }

    @Test("USB: a search that replaces another one waits for the same start of the helper")
    func sharedStart() async throws {
        let certificate = try MacIdentity().certificate
        let adb = LinkFakeAdb(answers: [LinkFakeAdb.answer(certificate)], localPort: 6001)
        var phone = phone
        phone.certificate = certificate
        let finder = UsbFinder(adb: adb, files: linkHelperFiles, clock: LinkTestClock())
        let attached = LinkBox(false)
        let watching = Task { await finder.watch { attached.value = true } }
        await adb.show("SER1 device usb:1")
        #expect(await linkEventually { attached.value })

        await adb.hold(true)
        let first = Task { [phone] in try await all(finder, phone) }
        #expect(await linkEventually { await adb.log == ["start"] })
        first.cancel()
        _ = try? await first.value
        let second = Task { [phone] in try await all(finder, phone) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(await adb.log == ["start"], "the helper is started once")

        // Paired again meanwhile: the old start would answer for the old pairing.
        let other = Task { [self] in try await all(finder, self.phone) }
        #expect(await linkEventually { await adb.log == ["start", "start"] })
        await adb.hold(false)
        #expect(try await second.value.count == 1)
        await #expect(throws: (any Error).self) { try await other.value }

        // "Forget This Phone": nothing goes on that could bring the helper back.
        await adb.hold(true)
        let before = await adb.log.count
        let last = Task { [phone] in try await all(finder, phone) }
        #expect(await linkEventually { await adb.log.count == before + 1 })
        await finder.endStarts()
        await adb.hold(false)
        _ = try? await last.value
        #expect(await adb.log.count == before + 1)
        watching.cancel()
        await watching.value
    }
}
