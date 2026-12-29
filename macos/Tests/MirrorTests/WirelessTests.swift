import Foundation
import Network
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// Ways to the phone that need no cable: Wireless debugging, Bonjour, the phone's hotspot.
@Suite("Phone without a cable", .timeLimit(.minutes(1)))
struct WirelessTests {
    private static let name = "adb-SER1-AbCdEf._adb-tls-connect._tcp"
    private static let network = "56: wlan0: <BROADCAST> mtu 1500\n    inet 192.0.2.44/24 brd 192.0.2.255 scope global wlan0\n"

    private func all(_ finder: any LinkFinder, _ phone: PairedPhone) async throws -> [LinkPath] {
        var paths: [LinkPath] = []
        for try await path in finder.paths(for: phone) { paths.append(path) }
        return paths
    }

    @Test("Wireless debugging: the helper starts on the paired phone, and the link goes to the phone's own address")
    func wirelessDebugging() async throws {
        let certificate = try MacIdentity().certificate
        let phone = PairedPhone(serial: "SER1", model: "", certificate: certificate, port: 1)
        let adb = LinkFakeAdb(answers: [LinkFakeAdb.answer(certificate, port: 5000)])
        await adb.setWireless([Self.name: "SER1", "192.0.2.9:4000": "SER2"], network: Self.network)
        let finder = WirelessFinder(adb: adb, files: linkHelperFiles, clock: LinkTestClock())
        let changes = LinkBox(0)
        let watching = Task { await finder.watch { changes.edit { $0 += 1 } } }
        defer { watching.cancel() }

        await adb.show("SER1 device usb:1\n\(Self.name) offline")
        #expect(try await all(finder, phone).isEmpty, "the cable has a finder of its own")
        #expect(changes.value == 0)

        await adb.show("192.0.2.9:4000 device\n\(Self.name) device")
        #expect(await linkEventually { changes.value == 1 })
        #expect(try await all(finder, phone) == [LinkPath(.wireless, host: "192.0.2.44", port: 5000, helperPort: 5000)])
        #expect(await adb.log == ["start"], "nothing goes to somebody else's phone, and nothing through a forward")

        var other = phone
        other.serial = "SER3"
        #expect(try await all(finder, other).isEmpty)
        #expect(await adb.log == ["start"])
    }

    @Test("Wireless debugging: a restarted phone is found by itself, without a cable and without \"Try Again\"")
    func restarted() async throws {
        let store = MemoryPairingStore()
        let phone = try LinkFakePhone(mac: await store.identityOrNew())
        let port = try await phone.addPath().port
        try await store.save(PairedPhone(serial: "SER1", model: "", certificate: phone.identity.certificate, port: 1))
        let adb = LinkFakeAdb(answers: [LinkFakeAdb.answer(phone.identity.certificate, port: Int(port))])
        // The fake phone listens on this Mac only.
        await adb.setWireless([Self.name: "SER1"], network: "inet 127.0.0.1/8 scope host lo\n")
        let finder = WirelessFinder(adb: adb, files: linkHelperFiles)
        let link = PhoneLink(store: store, finders: [finder], triggers: [finder], build: "test")
        try await link.start()
        #expect(await linkEventually { await link.lastFailure != nil })
        #expect(await link.state == .away)
        await adb.show("\(Self.name) device")
        #expect(await linkEventually { await link.state == .ready })
        #expect(await link.idle?.path.kind == .wireless)
        #expect(await store.phone()?.addresses == ["127.0.0.1"])
        await link.stop()
    }

    @Test("Bonjour: a phone that joins the Wi-Fi starts a search, one that leaves does not, and only a few are asked")
    func bonjour() async {
        @Sendable func service(_ number: Int) -> NWEndpoint { .service(name: "Mirror \(number)", type: BonjourBrowser.service, domain: "local.", interface: nil) }
        let (lists, feed) = AsyncStream<Set<NWEndpoint>>.makeStream()
        let asked = LinkBox(0), changes = LinkBox(0)
        let browser = BonjourBrowser(browse: { lists }, resolve: { endpoint in
            asked.edit { $0 += 1 }
            return endpoint == service(1) ? nil : .hostPort(host: "192.0.2.44", port: 47113)
        })
        let watching = Task { await browser.watch { changes.edit { $0 += 1 } } }
        func paths() async -> [LinkPath] {
            var paths: [LinkPath] = []
            let phone = PairedPhone(serial: "", model: "", certificate: Data(), port: 1)
            do { for try await path in browser.finder.paths(for: phone) { paths.append(path) } } catch { Issue.record(error) }
            return paths
        }
        #expect(await paths().isEmpty)
        feed.yield([service(1)])
        #expect(await linkEventually { changes.value == 1 })
        #expect(await paths().isEmpty, "it has no address")
        feed.yield([service(1), service(2)])
        #expect(await linkEventually { changes.value == 2 })
        // The port comes from the announcement, so the link remembers it once the phone has proven who it is.
        #expect(await paths() == [LinkPath(.bonjour, host: "192.0.2.44", port: 47113, helperPort: 47113)])
        feed.yield([service(2)])
        feed.yield(Set((2...40).map(service)))
        #expect(await linkEventually { changes.value == 3 })
        asked.value = 0
        _ = await paths()
        #expect(asked.value == BonjourBrowser.most)
        feed.finish()
        await watching.value
        #expect(await paths().isEmpty)
    }

    @Test("Bonjour: the real browser finds a real service on this Mac, and knows its address without a connection")
    func realBonjour() async throws {
        let listener = try NWListener(using: .tcp)
        listener.service = .init(name: "Mirror test \(UUID().uuidString.prefix(8))", type: BonjourBrowser.service)
        let connections = LinkBox(0)
        listener.newConnectionHandler = { connection in
            connections.edit { $0 += 1 }
            connection.cancel()
        }
        listener.start(queue: DispatchQueue(label: "announced"))
        defer { listener.cancel() }
        let browser = BonjourBrowser()
        let watching = Task { await browser.watch {} }
        defer { watching.cancel() }
        let phone = PairedPhone(serial: "", model: "", certificate: Data(), port: 1)
        #expect(await linkEventually {
            var ports: [UInt16?] = []
            do { for try await path in browser.finder.paths(for: phone) { ports.append(path.helperPort) } } catch { return false }
            return ports.contains(listener.port?.rawValue ?? 0)
        })
        #expect(connections.value == 0)
    }

    @Test("An Android hotspot is known by its lease")
    func hotspot() async {
        let lease = """
        router (ip_mult): {10.0.0.1}
        vendor_specific (opaque): 
        0000  41 4e 44 52 4f 49 44 5f  4d 45 54 45 52 45 44     ANDROID_METERED 
        end (none):
        """
        #expect(AndroidHotspot.isAndroid(lease))
        #expect(!AndroidHotspot.isAndroid("domain_name (string): ANDROID_METERED\nrouter (ip_mult): {10.0.0.1}\n"))
        #expect(!AndroidHotspot.isAndroid("") && !AndroidHotspot.isAndroid("vendor_specific (opaque):"))
        struct Leases: CommandRunning {
            let lease: String
            func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
                CommandResult(exitCode: 0, stdout: arguments.last == "en1" ? lease : "")
            }
        }
        #expect(await AndroidHotspot.isJoined(interfaces: ["en0", "en1"], runner: Leases(lease: lease)))
        #expect(await !AndroidHotspot.isJoined(interfaces: ["en0"], runner: Leases(lease: lease)))
    }
}
