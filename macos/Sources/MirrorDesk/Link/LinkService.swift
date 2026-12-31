import Foundation
import MirrorLink

/// The link with everything it needs from this Mac: adb, the helper's files, a pairing store and
/// the finders. The app and the command line tools both use it.
public struct LinkService: Sendable {
    /// On unless the user turns it off: `defaults write dev.mirror.mac MirrorLink.enabled -bool false`.
    public static let enabledKey = "MirrorLink.enabled"

    public static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) == nil || defaults.bool(forKey: enabledKey)
    }

    public let link: PhoneLink
    private let pairing: UsbPairing
    private let usb: UsbFinder
    private let wireless: WirelessFinder
    private let store: any PairingStore
    private let code: CodePairing

    /// `addresses` holds the phone's last Wi-Fi address, which adb reads over the cable.
    public init(
        adb: any AdbBridge, files: HelperFiles, store: any PairingStore, addresses: any SavedPhoneStore,
        finders: [any LinkFinder] = [LastAddressFinder(), GatewayFinder()], triggers: [any LinkTrigger] = [NetworkTrigger()],
        bonjour: BonjourBrowser? = nil, scans: @escaping @Sendable () -> AsyncStream<Set<String>> = { AsyncStream { $0.finish() } },
        sleep: any MacSleep = WorkspaceSleep(), clock: any LinkClock = SystemLinkClock()
    ) {
        let usb = UsbFinder(adb: adb, files: files)
        let wireless = WirelessFinder(adb: adb, files: files)
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        link = PhoneLink(store: store, finders: [usb, wireless, SavedAddressFinder(store: addresses)] + finders + [bonjour?.finder].compactMap { $0 },
                         triggers: [usb, wireless] + triggers + [bonjour].compactMap { $0 }, sleep: sleep, build: build ?? "dev")
        pairing = UsbPairing(adb: adb, files: files)
        (self.usb, self.wireless) = (usb, wireless)
        self.store = store
        code = CodePairing(adb: adb, clock: clock, scans: scans)
    }

    /// Pairs the phone on the cable and starts to use it. Replaces an older pairing on both sides.
    public func pair(serial: String, model: String?, onStep: @Sendable (PairingStep) -> Void = { _ in }) async throws {
        await endStarts()
        _ = try await pairing.pair(AttachedPhone(serial: serial, model: model), store: store, onStep: onStep)
        try await link.loadPairing()
    }

    /// Pairs the phone that scans `code`. It has to be in a Wi-Fi with this Mac. The first step starts when it has
    /// read the code.
    func pair(_ code: PairingCode, onStep: @escaping @Sendable (PairingStep) -> Void) async throws {
        let phone = try await self.code.connect(code) { onStep(.installing) }
        await endStarts()
        try await pairing.pairWireless(phone, store: store, onStep: onStep)
        try await link.loadPairing()
    }

    /// What the phone on the cable looks like.
    package func look(serial: String) async throws -> PhoneLook { try await pairing.look(serial: serial) }

    /// Forgets the phone on this Mac. With a `serial`, also takes Mirror's helper and the pairing off the
    /// phone. The link stays ready for another phone.
    func forget(serial: String?) async throws {
        try await link.forget()
        await endStarts()
        if let serial { try await pairing.remove(serial: serial) }
    }

    private func endStarts() async {
        await usb.endStarts()
        await wireless.endStarts()
    }

    /// Ends the link for good and deletes the helper, its files and the pairing from the phone.
    public func removeFromPhone(serial: String) async throws {
        await link.stop()
        await endStarts()
        try await pairing.remove(serial: serial)
    }

    /// `PhoneLink.stop` for the moment before the process exits, when nothing async would finish.
    func stopNow(seconds: Double = 2) {
        let done = DispatchSemaphore(value: 0)
        Task.detached { [link] in
            await link.stop()
            // The last messages are on their way. A phone that misses them waits 70 s.
            try? await Task.sleep(for: .milliseconds(100))
            done.signal()
        }
        _ = done.wait(timeout: .now() + seconds)
    }
}

extension AdbServer {
    /// The adb server on this Mac, started with the adb at `adbPath` when none runs.
    public init(adbPath: String) {
        self.init {
            let result = try await ProcessCommandRunner().run(adbPath, ["start-server"])
            if result.exitCode != 0 { throw PairingFailure.adb(result.stderr) }
        }
    }
}

/// The phone's Wi-Fi address, which adb read while the cable was in. The link itself learns an
/// address only from a connection over Wi-Fi.
struct SavedAddressFinder: LinkFinder {
    let kind = LinkPath.Kind.lastAddress
    let store: any SavedPhoneStore

    func paths(for phone: PairedPhone) -> AsyncThrowingStream<LinkPath, any Error> {
        AsyncThrowingStream { feed in
            // `LastAddressFinder` tries the others.
            if let address = store.loadAddress(), !phone.addresses.contains(address),
               let path = LinkPath(kind, host: address, port: phone.port) { feed.yield(path) }
            feed.finish()
        }
    }
}
