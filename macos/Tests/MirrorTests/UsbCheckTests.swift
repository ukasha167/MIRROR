import Foundation
import Testing
@testable import MirrorDesk

/// The app checks for the phone every 5 s. A check must not change anything on the phone:
/// `adb tcpip` cuts USB and ends every session (B1), and approving the current network
/// trusts any Wi-Fi the phone is on (B12). See docs/audit/fake-adb.sh.
struct UsbCheckTests {
    /// Runs the real `docs/audit/fake-adb.sh` in front of a stub phone, so no hardware is needed.
    final class FakeNetwork {
        let dir: URL
        var adbPath: String { dir.appendingPathComponent("adb").path }

        init(breaking mode: String) throws {
            dir = FileManager.default.temporaryDirectory.appendingPathComponent("mirror-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            let fake = root.appendingPathComponent("docs/audit/fake-adb.sh").path
            try script("phone", """
            #!/bin/sh
            case "$*" in
              "devices -l")
                echo "List of devices attached"
                echo "SER1 device usb:1048576X model:Pixel_7_Pro transport_id:1"
                echo "10.0.0.7:41234 device model:Pixel_7_Pro transport_id:2" ;;
              *"ip -f inet addr show") echo "    inet 10.0.0.7/24 brd 10.0.0.255 scope global wlan0" ;;
              *"pm path"*) echo "package:/data/app/base.apk" ;;
              *"am broadcast"*) echo 'Broadcast completed: result=-1, data="approved:Cafe"' ;;
            esac
            """)
            try script("adb", """
            #!/bin/sh
            export BREAK=\(mode) REAL_ADB='\(dir.path)/phone' ADB_LOG='\(dir.path)/log'
            exec /bin/zsh '\(fake)' "$@"
            """)
        }

        deinit { try? FileManager.default.removeItem(at: dir) }

        private func script(_ name: String, _ body: String) throws {
            let url = dir.appendingPathComponent(name)
            try body.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }

        /// Every adb call so far, without the timestamp.
        func calls() throws -> [String] {
            try String(contentsOf: dir.appendingPathComponent("log"), encoding: .utf8)
                .split(whereSeparator: \.isNewline)
                .map { $0.split(separator: " ", maxSplits: 1).last.map(String.init) ?? "" }
        }
    }

    @Test("Cable in, phone's Wi-Fi unreachable: repeated checks never restart adb or approve the network")
    func isolatedNetwork() async throws {
        let network = try FakeNetwork(breaking: "isolated")
        let store = MemoryPhoneStore()
        let locator = PhoneLocator(adb: AdbClient(adbPath: network.adbPath), store: store, gateway: { nil })
        for _ in 0..<3 {
            #expect(try await locator.locate() == PhoneEndpoint(serial: "SER1", transport: .usb, model: "Pixel 7 Pro"))
        }
        let calls = try network.calls()
        #expect(calls.filter { $0 == "devices -l" }.count == 3)
        #expect(!calls.contains { $0.contains("tcpip") })
        #expect(!calls.contains { $0.contains("am broadcast") || $0.contains("pm grant") })
        #expect(store.address == "10.0.0.7")
    }

    @Test("Cable out: the fake network leaves only the Wi-Fi connection")
    func noCable() async throws {
        let network = try FakeNetwork(breaking: "nousb")
        let phone = try await PhoneLocator(adb: AdbClient(adbPath: network.adbPath), store: MemoryPhoneStore(),
                                           gateway: { nil }).locate()
        #expect(phone == PhoneEndpoint(serial: "10.0.0.7:41234", transport: .wifi, model: "Pixel 7 Pro"))
    }
}
