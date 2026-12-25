import Foundation
import MirrorLink

/// The link for a command line tool. It pairs over the cable, keeps the pairing in memory, and
/// takes everything off the phone at the end. It never touches the keychain.
///
/// A phone holds one pairing. The app has to pair again after a tool used this.
public struct TemporaryLink: Sendable {
    public let service: LinkService
    /// The phone on the cable.
    public let phone: PhoneEndpoint
    public var link: PhoneLink { service.link }

    private struct Address: SavedPhoneStore {
        let value: String?
        func loadAddress() -> String? { value }
        func saveAddress(_ address: String) {}
    }

    /// Returns when the helper on the phone answered. `before` gets the phone's serial while nothing on the
    /// phone has changed yet, and stops everything when it throws.
    public static func open(
        adb: AdbClient, server: ScrcpyServer, before: @Sendable (_ serial: String) async throws -> Void = { _ in }
    ) async throws -> TemporaryLink {
        guard let device = try await adb.devices().first(where: { $0.transport == .usb && $0.isReady }) else {
            throw PairingFailure.adb("no phone on the cable")
        }
        try await before(device.serial)
        guard let helper = MirrorHelper.locate() else {
            throw CommandError.notFound(tool: "mirror-helper.jar", searched: ["build. Run make helper"])
        }
        let address = Address(value: try? await adb.wifiAddress(serial: device.serial))
        let service = LinkService(adb: AdbServer(adbPath: adb.adbPath), files: try await helper.files(with: server),
                                  store: MemoryPairingStore(), addresses: address)
        let phone = PhoneEndpoint(serial: device.serial, transport: .usb, model: device.model ?? "Phone")
        do {
            try await service.link.start()
            try await service.pair(serial: phone.serial, model: phone.model)
            let states = service.link.states
            try await withDeadline(.seconds(15), SystemLinkClock(), else: .silent(waitingFor: "the helper", after: .seconds(15))) {
                for await state in states where state == .ready { return }
            }
        } catch {
            try? await service.removeFromPhone(serial: phone.serial)
            throw error
        }
        return TemporaryLink(service: service, phone: phone)
    }

    /// The size of the phone's own screen in dp. The phone tells it right after the link is ready.
    public func screen() async -> CGSize? {
        for _ in 0..<40 {
            if let screen = await link.phone?.screen { return CGSize(width: screen.width, height: screen.height) }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    /// Pixels for each 160 dp of the phone's own screen. After `screen`.
    public func dpi() async -> Double? { await link.phone?.screen?.dpi }

    public func remove() async throws { try await service.removeFromPhone(serial: phone.serial) }
}
