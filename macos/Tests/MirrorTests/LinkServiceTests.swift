import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// Everything around the link in the app: the setting, the files and the menu.
@Suite("Link in the app", .timeLimit(.minutes(1)))
struct LinkServiceTests {
    private struct Address: SavedPhoneStore {
        var value: String?
        func loadAddress() -> String? { value }
        func saveAddress(_ address: String) {}
    }

    private struct Runner: CommandRunning {
        var result = CommandResult(exitCode: 0, stdout: "")
        func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult { result }
    }

    @Test("The link is on by default. Turned off, the app shows and starts nothing of it")
    @MainActor func off() async throws {
        let name = "mirror-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(LinkService.isEnabled(defaults))
        defaults.set(false, forKey: "MirrorLink.enabled")
        #expect(!LinkService.isEnabled(defaults))

        let runner = Runner(result: CommandResult(exitCode: 0, stdout: "SER1 device usb:1X model:Fake\n"))
        let desk = DeskController(adb: AdbClient(adbPath: "adb", runner: runner), server: ScrcpyServer(path: "/dev/null", version: "5.2"),
                                  locator: { PhoneLocator(adb: $0, store: Address(), gateway: { nil }) })
        desk.clipboardEnabled = false
        #expect(!desk.canOpen(.desk))
        await desk.refresh()
        #expect(desk.link == nil && !desk.showsLink && !desk.canPair)
        #expect(desk.canOpen(.desk) && desk.linkSession(for: .desk) == nil)
    }

    @Test("Pairing waits for the menu. Then windows use the link, except for the phone's own screen")
    @MainActor func menu() async throws {
        let store = MemoryPairingStore()
        let phone = try LinkFakePhone(mac: await store.identityOrNew())
        let path = try await phone.addPath()
        let adb = LinkFakeAdb(answers: [LinkFakeAdb.answer(phone.identity.certificate)], localPort: path.port)
        await adb.show("SER1 device usb:1X model:Fake")
        let runner = Runner(result: CommandResult(exitCode: 0, stdout: "SER1 device usb:1X model:Fake\n"))
        let desk = DeskController(adb: AdbClient(adbPath: "adb", runner: runner), server: ScrcpyServer(path: "/dev/null", version: "5.2"),
                                  locator: { PhoneLocator(adb: $0, store: Address(), gateway: { nil }) })
        desk.clipboardEnabled = false
        await desk.startLink(LinkService(adb: adb, files: linkHelperFiles, store: store, addresses: Address(), finders: [], triggers: []))
        #expect(desk.showsLink && !desk.canPair)
        await desk.refresh()
        #expect(desk.canPair && desk.linkState == .notSetUp)
        #expect(desk.linkSession(for: .desk) == nil)
        #expect(await adb.log.isEmpty)

        desk.pairPhone()
        #expect(!desk.canPair)
        #expect(await linkEventually { await desk.linkState == .ready })
        #expect(await linkEventually { await MainActor.run { !desk.isPairing } })
        #expect(desk.linkLabel == "New link: ready")
        #expect(desk.linkSession(for: .desk) is LinkWindowSession)
        #expect(desk.linkSession(for: .app("com.example.app")) is LinkWindowSession)
        #expect(desk.linkSession(for: .panelOff) == nil)
        desk.link?.stopNow()
        #expect(await adb.forwards.isEmpty)
    }

    @Test("A phone that was away is looked for again when adb finds it, a window opens or a window is lost")
    @MainActor func searchesAgain() async throws {
        let mac = try MacIdentity()
        let phone = try LinkFakePhone(mac: mac)
        let store = MemoryPairingStore(identity: mac, phone: PairedPhone(
            serial: "SER1", model: "", certificate: phone.identity.certificate, port: 1))
        let path = try await phone.addPath()
        let wifi = LinkTestFinder(.lastAddress)
        let runner = Runner(result: CommandResult(exitCode: 0, stdout: "SER1 device usb:1X model:Fake\n"))
        let desk = DeskController(adb: AdbClient(adbPath: "adb", runner: runner), server: ScrcpyServer(path: "/dev/null", version: "5.2"),
                                  locator: { PhoneLocator(adb: $0, store: Address(), gateway: { nil }) })
        desk.clipboardEnabled = false
        let service = LinkService(adb: LinkFakeAdb(answers: []), files: linkHelperFiles, store: store, addresses: Address(),
                                  finders: [wifi], triggers: [])
        await desk.startLink(service)
        func reaches(_ state: LinkState) async -> Bool { await linkEventually { await desk.linkState == state } }
        func loseIt() async {
            wifi.paths.value = []
            await phone.cut()
            #expect(await reaches(.away))
            wifi.paths.value = [path]
        }
        #expect(await linkEventually { await service.link.lastFailure != nil })
        #expect(await reaches(.away))

        // No adb: a window may open, and its session does the search.
        #expect(desk.canOpen(.desk) && !desk.canOpen(.panelOff))
        wifi.paths.value = [path]
        let session = try #require(desk.linkSession(for: .desk))
        let config = NativeMirrorConfig(mode: .defaultDesk, serverPath: "")
        try await session.start(config, on: PhoneEndpoint(serial: "", transport: .wifi, model: ""), app: nil)
        session.stop()
        #expect(await reaches(.ready))

        await loseIt()
        await desk.refresh()
        #expect(await reaches(.ready))

        // The same phone on adb is no news, so nothing polls.
        await loseIt()
        let accepted = await phone.accepted
        await desk.refresh()
        try await Task.sleep(for: .milliseconds(50))
        #expect(await phone.accepted == accepted && desk.linkState == .away)
        #expect(desk.linkSession(for: .desk) == nil)
        desk.windowLost()
        #expect(await reaches(.ready))
        desk.link?.stopNow()
    }

    @Test("The phone's Wi-Fi address from adb is one more way to the phone")
    func savedAddress() async throws {
        var phone = PairedPhone(serial: "SER1", model: "", certificate: Data(), port: 47113)
        func paths(_ address: String?) async throws -> [LinkPath] {
            var found: [LinkPath] = []
            for try await path in SavedAddressFinder(store: Address(value: address)).paths(for: phone) { found.append(path) }
            return found
        }
        #expect(try await paths("192.0.2.7") == [LinkPath(.lastAddress, host: "192.0.2.7", port: 47113)])
        #expect(try await paths(nil).isEmpty)
        phone.addresses = ["192.0.2.7"]
        #expect(try await paths("192.0.2.7").isEmpty)
    }

    @Test("The helper is found like the server, and tells its version")
    func helper() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for folder in ["Resources", "build"] {
            let file = root.appendingPathComponent("\(folder)/mirror-helper.jar")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: file)
        }
        let resources = root.appendingPathComponent("Resources").path
        let inBuild = MirrorHelper.locate(environment: [:], bundleResources: nil, repoRoot: root.path)
        #expect(inBuild?.path == "\(root.path)/build/mirror-helper.jar")
        let bundled = MirrorHelper.locate(environment: [:], bundleResources: resources, repoRoot: root.path)
        let helper = try #require(bundled)
        #expect(helper.path == "\(resources)/mirror-helper.jar")

        let server = ScrcpyServer(path: helper.path, version: "5.2")
        let code = "\u{0}\u{10}1.0-3f9a0c1b2d4e\u{0}1.0"
        #expect(try await helper.files(with: server, runner: Runner(result: .init(exitCode: 0, stdout: code))).version == "1.0-3f9a0c1b2d4e")
        await #expect(throws: CommandError.self) { try await helper.files(with: server, runner: Runner()) }
    }

    private static let built = MirrorHelper.locate(environment: [:], bundleResources: nil)

    @Test("The helper in build/ tells its version", .enabled(if: built != nil, "run make helper first"))
    func builtHelper() async throws {
        let helper = try #require(Self.built)
        let files = try await helper.files(with: ScrcpyServer(path: helper.path, version: "5.2"))
        #expect(files.version.hasPrefix("\(LinkVersion.major).\(LinkVersion.minor)-"))
        #expect(files.helper.count > 1000)
    }

    @Test("Removing the link from the phone reports what stayed there")
    func remove() async throws {
        let done = #"{"running":false,"stopped":true}"#
        try await UsbPairing(adb: LinkFakeAdb(answers: [done]), files: linkHelperFiles).remove(serial: "SER1")
        for answer in [done + "\nleft", #"{"error":"no answer"}"#] {
            await #expect(throws: PairingFailure.self) {
                try await UsbPairing(adb: LinkFakeAdb(answers: [answer]), files: linkHelperFiles).remove(serial: "SER1")
            }
        }
    }

    @Test("The package carries both programs for the phone")
    func package() throws {
        let script = try String(contentsOfFile: "\(ScrcpyServer.repoRoot)/scripts/package-macos.sh", encoding: .utf8)
        #expect(script.contains("HELPER=$ROOT/build/mirror-helper.jar\n"))
        #expect(script.contains("cp $SERVER $HELPER $APP/Contents/Resources/"))
    }
}
