import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// The connector with a phone and an adb in memory, from the first cable to "Forget This Phone".
@MainActor
@Suite("Phone connector", .timeLimit(.minutes(1)))
struct PhoneConnectorTests {
    final class Addresses: SavedPhoneStore, @unchecked Sendable {
        private let box = LinkBox<String?>(nil)
        func loadAddress() -> String? { box.value }
        func saveAddress(_ address: String) { box.value = address }
        func forgetAddress() { box.value = nil }
    }

    private static let cable = "SER1 device usb:1X model:Pixel_7_Pro"
    private static let look = "{\"dpi\":420,\"corner\":50}"

    /// Everything around one connector.
    @MainActor final class Bench {
        let store = MemoryPairingStore()
        let adb: LinkFakeAdb
        let clock = LinkTestClock()
        let looks = SavedLook(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let addresses = Addresses()
        /// How often the USB port was reset.
        let resets = LinkBox(0)
        let isOnHotspot = LinkBox(false)
        let connector: PhoneConnector
        let service: LinkService
        let phone: LinkFakePhone
        /// Where the fake phone listens on this Mac.
        let port: UInt16
        /// Tells which codes Mirror's app on a phone has read.
        let scans: AsyncStream<Set<String>>.Continuation
        private var follower: Task<Void, Never>?

        init() async throws {
            let (names, scans) = AsyncStream<Set<String>>.makeStream()
            self.scans = scans
            phone = try LinkFakePhone(mac: await store.identityOrNew())
            let path = try await phone.addPath()
            port = path.port
            adb = LinkFakeAdb(answers: [LinkFakeAdb.answer(phone.identity.certificate)], localPort: path.port)
            await adb.set(look: PhoneConnectorTests.look)
            let home = MacNetworks(ranges: [.init(address: MacNetworks.number("192.168.1.20")!, mask: 0xffff_ff00)])
            connector = PhoneConnector(looks: looks, addresses: addresses, clock: clock, networks: { home }, isOnHotspot: { [isOnHotspot] in isOnHotspot.value }, resetUsb: { [resets] in
                resets.edit { $0 += 1 }
                return true
            })
            service = LinkService(adb: adb, files: linkHelperFiles, store: store, addresses: addresses, finders: [], triggers: [], scans: { names }, clock: clock)
        }

        /// What `DeskController` does in the app.
        func start() async throws {
            connector.start(service, adb: adb)
            follower = Task { [service, connector] in
                for await state in service.link.states { connector.linkChanged(to: state, await service.link.phone) }
            }
            try await service.link.start()
            connector.linkChanged(to: await service.link.state, await service.link.phone)
        }

        func end() async {
            follower?.cancel()
            connector.stop()
            await service.link.stop()
            looks.forget()
        }

        func shows(_ title: String) async -> Bool {
            await linkEventually { await MainActor.run { self.connector.screen?.title == title } }
        }
    }

    private func bench(_ body: (Bench) async throws -> Void) async throws { try await Self.bench(body) }

    static func bench(_ body: (Bench) async throws -> Void) async throws {
        let bench = try await Bench()
        try await bench.start()
        do { try await body(bench) } catch {
            await bench.end()
            throw error
        }
        await bench.end()
    }

    @Test("A new wallpaper comes over the link, and is still there after a new start")
    func wallpaper() async throws {
        try await bench { bench in
            await bench.adb.show(Self.cable)
            #expect(await linkEventually { await MainActor.run { bench.connector.facts.setUp == .pictures } })
            bench.connector.wallpaperCame(PhoneWallpaper(number: 8, changed: true, jpeg: Data([1, 2])))
            #expect(bench.looks.load()?.look.wallpaper == Data([1, 2]) && bench.looks.load()?.wallpaperNumber == 8)
            // The phone could not read it, and then a live one.
            bench.connector.wallpaperCame(PhoneWallpaper(number: 9, changed: false, jpeg: Data()))
            #expect(bench.connector.saved?.look.wallpaper != nil && bench.connector.saved?.wallpaperNumber == 8)
            bench.connector.wallpaperCame(PhoneWallpaper(number: 9, changed: true, jpeg: Data()))
            #expect(bench.looks.load()?.look.wallpaper == nil && bench.looks.load()?.wallpaperNumber == 9)
        }
    }

    @Test("The first phone is paired by itself, and the ticks follow what is really done")
    func setUp() async throws {
        try await bench { bench in
            #expect(await bench.shows("Connect your phone"))
            await bench.adb.show("SER1 unauthorized usb:1X")
            #expect(await bench.shows("Tap Allow on your phone"))
            #expect(await bench.adb.log.isEmpty, "nothing goes to a phone that did not allow it")
            // The window starts its session at this moment, and nothing else tells it.
            let mayStart = LinkBox(false)
            bench.connector.onPaired = { mayStart.value = bench.connector.wantsSession || !bench.connector.facts.isReachable }
            await bench.adb.show(Self.cable)
            #expect(await linkEventually { await MainActor.run { bench.connector.facts.setUp == .pictures && bench.connector.facts.isReachable } })
            #expect(mayStart.value && bench.connector.wantsSession)
            #expect(bench.connector.screen?.ticks.map(\.state) == [.done, .done, .working])
            bench.connector.sessionChanged(.starting)
            bench.connector.sessionChanged(.live)
            #expect(bench.connector.screen?.text == "You can unplug the cable.")
            bench.clock.advance(PhoneConnector.doneTime)
            #expect(await linkEventually { await MainActor.run { bench.connector.screen == nil } })
            // Its looks are read once and kept.
            #expect(await linkEventually { await MainActor.run { bench.looks.load()?.look.corner != nil } })
            #expect(await bench.adb.log.filter { $0 == "look" }.count == 1)
        }
    }

    @Test("A phone with an Android that is too old hears so before anything is installed on it")
    func tooOld() async throws {
        try await bench { bench in
            await bench.adb.set(android: 33)
            await bench.adb.show(Self.cable)
            #expect(await bench.shows("This Android is too old"))
            #expect(await bench.adb.log.isEmpty)
        }
    }

    @Test("A phone that was restarted waits for its first unlock, and two phones for the user")
    func waits() async throws {
        try await bench { bench in
            await bench.adb.set(unlocked: false)
            await bench.adb.show(Self.cable)
            #expect(await bench.shows("Unlock your phone once"))
            #expect(await bench.adb.log.isEmpty)
            await bench.adb.show(Self.cable + "\nSER2 device usb:2X model:Other")
            #expect(await bench.shows("Two phones are connected"))
            await bench.adb.set(unlocked: true)
            await bench.adb.show(Self.cable)
            #expect(await bench.shows("Setting up your phone"))
        }
    }

    @Test("A forgotten phone stays forgotten while it is on the cable. Unplugged and plugged in, it pairs again")
    func forget() async throws {
        try await bench { bench in
            await bench.adb.show(Self.cable)
            #expect(await linkEventually { await MainActor.run { bench.looks.load()?.look.corner != nil && bench.connector.facts.isReachable } })
            bench.addresses.saveAddress("192.168.1.230")
            try await bench.connector.forget()
            #expect(await bench.shows("Pair this phone?"))
            #expect(bench.looks.load() == nil && bench.addresses.loadAddress() == nil && bench.connector.saved == nil)
            #expect(await bench.store.phone() == nil)
            #expect(await bench.adb.log.contains("left"), "the phone's side goes too")
            let pushes = await bench.adb.log.count
            await bench.adb.show(Self.cable)
            try await Task.sleep(for: .milliseconds(100))
            #expect(await bench.adb.log.count == pushes)
            await bench.adb.show("")
            #expect(await bench.shows("Connect your phone"))
            await bench.adb.show(Self.cable)
            #expect(await bench.shows("Setting up your phone"))
        }
    }

    @Test("Forgetting during a session shows no \"Connecting to\", and starts no new session")
    func forgetLive() async throws {
        try await bench { bench in
            await bench.adb.show(Self.cable)
            #expect(await linkEventually { await MainActor.run { bench.looks.load()?.look.corner != nil && bench.connector.facts.isReachable } })
            bench.connector.sessionChanged(.starting)
            bench.connector.sessionChanged(.live)
            #expect(await linkEventually {
                await MainActor.run { bench.clock.advance(PhoneConnector.doneTime) }
                return await MainActor.run { bench.connector.screen == nil }
            })
            var titles: [String?] = []
            bench.connector.onScreen = { titles.append($0?.title) }
            try await bench.connector.forget {
                bench.connector.sessionChanged(.none)
                #expect(!bench.connector.wantsSession)
                // Old news, on its way since before.
                bench.connector.linkChanged(to: .ready, PairedPhone(serial: "SER1", model: "Pixel 7 Pro", certificate: Data(), port: 1))
            }
            #expect(await bench.shows("Pair this phone?"))
            #expect(titles == ["Pair this phone?"])
        }
    }

    @Test("On the phone's hotspot, with the helper gone, the old Wi-Fi address does not lead to \"Different Wi-Fi\"")
    func hotspot() async throws {
        try await bench { bench in
            await bench.adb.show(Self.cable)
            #expect(await linkEventually { await MainActor.run { bench.connector.facts.isReachable } })
            bench.connector.sessionChanged(.starting)
            bench.connector.sessionChanged(.live)
            bench.connector.sessionChanged(.none)
            bench.clock.advance(PhoneConnector.doneTime)
            bench.addresses.saveAddress("255.255.255.255")
            bench.isOnHotspot.value = true
            await bench.phone.stop()
            await bench.adb.show("")
            #expect(await linkEventually { await MainActor.run { bench.connector.facts.failure != nil } })
            #expect(await bench.shows("Plug in once"))
            bench.isOnHotspot.value = false
            bench.connector.tryAgain()
            #expect(await bench.shows("Different Wi-Fi"))
        }
    }

    @Test("adb does not list a phone that macOS sees: the user is asked to plug it in again, not told about Wi-Fi")
    func lostCable() async throws {
        try await bench { bench in
            #expect(await linkEventually { await MainActor.run { bench.connector.attached != nil } })
            bench.connector.usbChanged(.init(debugging: true))
            #expect(bench.connector.screen?.title == "Connect your phone", "adb gets a moment first")
            let end = bench.clock.now + PhoneConnector.listTime
            #expect(await linkEventually { bench.clock.waits.contains(end) })
            bench.clock.advance(PhoneConnector.listTime)
            #expect(await bench.shows("Plug the cable in again"))
            // Out and in again. macOS tells both later than adb.
            await bench.adb.show(Self.cable)
            #expect(await bench.shows("Setting up your phone"))
            bench.connector.usbChanged(.init())
            bench.connector.usbChanged(.init(debugging: true))
            #expect(bench.connector.facts.cable == .ready)
            #expect(bench.resets.value == 0, "nobody waits for the phone")
        }
    }

    @Test("While the user waits, a lost phone gets one reset of the USB port before the user has to act")
    func usbReset() async throws {
        try await bench { bench in
            @MainActor func pass() async {
                let end = bench.clock.now + PhoneConnector.listTime
                #expect(await linkEventually { bench.clock.waits.contains(end) })
                bench.clock.advance(PhoneConnector.listTime)
            }
            #expect(await linkEventually { await MainActor.run { bench.connector.attached != nil } })
            bench.connector.usbChanged(.init(debugging: true))
            bench.connector.isWatched = true
            await pass()
            #expect(await linkEventually { bench.resets.value == 1 })
            #expect(bench.connector.facts.cable == .none)
            await pass()
            #expect(await bench.shows("Plug the cable in again"))
            #expect(bench.resets.value == 1)

            // Another program has the phone. That is what the user wants.
            await bench.adb.show("SER1 detached usb:1X")
            #expect(await bench.shows("Connect your phone"))
            // The next time is long after.
            bench.clock.advance(.seconds(60))
            await bench.adb.show("")
            #expect(await linkEventually { await MainActor.run { bench.connector.attached == [] } })
            await pass()
            #expect(await linkEventually { bench.resets.value == 2 })
            await bench.adb.show(Self.cable)
            #expect(await bench.shows("Setting up your phone"))
        }
    }

    @Test("A failed set-up says why, and the cable or the button starts it again")
    func failure() async throws {
        try await bench { bench in
            await bench.adb.set(answers: ["{\"error\":\"No space left.\"}"])
            await bench.adb.show(Self.cable)
            #expect(await bench.shows("The set-up did not finish"))
            #expect(bench.connector.screen?.text.contains("too little free space") == true)
            await bench.adb.set(answers: [LinkFakeAdb.answer(bench.phone.identity.certificate)])
            bench.connector.tryAgain()
            #expect(await linkEventually { await MainActor.run { bench.connector.facts.setUp == .pictures } })
        }
    }

    @Test("Three sessions without a picture end the hope, a picture brings it back")
    func failures() async throws {
        let bench = try await Bench()
        let connector = bench.connector
        connector.change { $0.phone = "Pixel"; $0.isReachable = true }
        for _ in 0..<3 {
            #expect(connector.screen?.title == "Connecting to")
            connector.sessionChanged(.starting)
            connector.sessionChanged(.none)
        }
        #expect(connector.screen?.title == "Something went wrong")
        connector.sessionChanged(.starting)
        connector.sessionChanged(.live)
        #expect(connector.screen == nil && connector.facts.failures == 0)
        // A break counts from its own start.
        bench.clock.advance(.seconds(60))
        connector.sessionChanged(.broken)
        #expect(connector.screen == nil)
        bench.clock.advance(ConnectScreen.quiet)
        #expect(await bench.shows("Reconnecting to"))
        await bench.end()
    }

    @Test("While the user looks, it searches again with longer and longer pauses. Behind other windows it does not")
    func retries() async throws {
        let bench = try await Bench()
        await bench.store.save(PairedPhone(serial: "SER1", model: "Pixel", certificate: bench.phone.identity.certificate, port: 1))
        try await bench.start()
        #expect(await bench.shows("Pixel is not nearby"))
        // Only the times at which the connector's own texts change.
        #expect(!bench.clock.waits.contains(bench.clock.now + PhoneConnector.retryPauses[0]))
        bench.connector.isWatched = true
        for pause in PhoneConnector.retryPauses.prefix(3) {
            #expect(await linkEventually { bench.clock.waits.contains(bench.clock.now + pause) }, "\(pause)")
            bench.clock.advance(pause)
        }
        bench.connector.isWatched = false
        #expect(await linkEventually { !bench.clock.waits.contains(bench.clock.now + PhoneConnector.retryPauses[3]) })
        await bench.end()
    }
}
