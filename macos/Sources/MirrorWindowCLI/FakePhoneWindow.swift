import AppKit
import MirrorDesk
import MirrorLink

/// Today's window on `scripts/perf/fake_phone.py`, to compare two builds of the Mac app. Uses no adb and no phone.
struct FakePhoneWindow {
    let port: UInt16
    /// The keys that `scripts/perf/fake-phone.sh` made.
    let keys: URL

    /// Returns the window, which has to be kept, once the link is ready.
    @MainActor func open(_ link: PhoneLink) -> MirrorWindowController {
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "SER1", transport: .usb, model: "Fake"), adbPath: "/usr/bin/false", serverPath: "", mode: .defaultDesk,
            app: PhoneApp(name: "Settings", package: "x", isSystem: false), session: LinkWindowSession(link: link))
        window.onStatus = { fputs("\($0)\n", stderr) }
        return window
    }

    func link() async throws -> PhoneLink {
        // The private key of openssl's EC format lies at bytes 7 to 38.
        let key = try file("mac.key.der")
        guard key.count >= 39 else { throw ReplayFailure(description: "mac.key.der has \(key.count) bytes. Expected 39 or more") }
        let identity = try JSONDecoder().decode(MacIdentity.self, from: JSONEncoder().encode([
            "privateKey": key[7..<39].base64EncodedString(), "certificate": file("mac.der").base64EncodedString(),
        ]))
        let phone = try PairedPhone(serial: "SER1", model: "Fake", certificate: file("phone.der"), port: port, addresses: ["127.0.0.1"])
        let link = PhoneLink(store: MemoryPairingStore(identity: identity, phone: phone), finders: [LastAddressFinder()], triggers: [], build: "bench")
        let states = link.states
        try await link.start()
        for await state in states where state == .ready { break }
        return link
    }

    private func file(_ name: String) throws -> Data { try Data(contentsOf: keys.appendingPathComponent(name)) }
}
