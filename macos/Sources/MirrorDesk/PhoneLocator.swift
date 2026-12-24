import Foundation

/// Remembers the phone's last Wi-Fi address between launches.
public protocol SavedPhoneStore: Sendable {
    func loadAddress() -> String?
    func saveAddress(_ address: String)
    func forgetAddress()
}

extension SavedPhoneStore {
    public func forgetAddress() {}
}

public struct UserDefaultsPhoneStore: SavedPhoneStore {
    private let key = "MirrorDesk.phoneWifiAddress"
    public init() {}
    public func loadAddress() -> String? { UserDefaults.standard.string(forKey: key) }
    public func saveAddress(_ address: String) { UserDefaults.standard.set(address, forKey: key) }
    public func forgetAddress() { UserDefaults.standard.removeObject(forKey: key) }
}

public struct PhoneEndpoint: Equatable, Sendable {
    /// The adb serial to pass to `-s` (hardware serial over USB, `ip:port` over Wi-Fi).
    public var serial: String
    public var transport: AdbDevice.Transport
    public var model: String

    public init(serial: String, transport: AdbDevice.Transport, model: String) {
        self.serial = serial
        self.transport = transport
        self.model = model
    }
}

public enum PhoneLocatorError: Error, Equatable, CustomStringConvertible {
    case noPhone
    case unauthorized(serial: String)

    public var description: String {
        switch self {
        case .noPhone:
            return "No phone found. Plug it in over USB, or turn on Wireless debugging on the phone."
        case .unauthorized(let serial):
            return "Phone \(serial) has not allowed this Mac. Unlock it and accept the USB debugging prompt."
        }
    }
}

/// Finds the phone over USB or a saved Wi-Fi address.
///
/// It runs every few seconds, so it only reads from the phone. It never runs `adb tcpip`:
/// that restarts adb on the phone, which cuts USB and ends every mirror and clipboard
/// session. Without the cable, the phone is found through Wireless debugging, which the
/// companion app turns on (see `CompanionSetup`).
public struct PhoneLocator: Sendable {
    /// The port a phone listens on after someone runs `adb tcpip 5555` by hand. Mirror never
    /// does, but such a phone still works, including on its own hotspot.
    public static let tcpipPort = 5555

    let adb: AdbClient
    let store: any SavedPhoneStore
    /// The Mac's default gateway. On the phone's hotspot that is the phone itself.
    let gateway: @Sendable () async -> String?

    public init(adb: AdbClient, store: any SavedPhoneStore = UserDefaultsPhoneStore(),
                gateway: @escaping @Sendable () async -> String? = { await PhoneLocator.defaultGateway() }) {
        self.adb = adb
        self.store = store
        self.gateway = gateway
    }

    /// Reads `gateway: 10.69.128.46` from `route -n get default`.
    public static func defaultGateway(runner: any CommandRunning = ProcessCommandRunner()) async -> String? {
        guard let result = try? await runner.run("/sbin/route", ["-n", "get", "default"]),
              result.exitCode == 0 else { return nil }
        return parseGateway(result.stdout)
    }

    static func parseGateway(_ output: String) -> String? {
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace).map(String.init)
            if fields.count >= 2, fields[0] == "gateway:" { return fields[1] }
        }
        return nil
    }

    /// `readAddress: false` skips saving the Wi-Fi address of a phone on the cable, which costs
    /// one more adb process.
    public func locate(readAddress: Bool = true) async throws -> PhoneEndpoint {
        let devices = try await adb.devices()

        if let usb = devices.first(where: { $0.transport == .usb }) {
            guard usb.isReady else { throw PhoneLocatorError.unauthorized(serial: usb.serial) }
            if readAddress, let address = try? await adb.wifiAddress(serial: usb.serial) { store.saveAddress(address) }
            // Prefer the cable while it is plugged in: more bandwidth, lower latency.
            return endpoint(usb)
        }

        if let wifi = devices.first(where: { $0.transport == .wifi && $0.isReady }) {
            return endpoint(wifi)
        }

        let saved = store.loadAddress()
        if let address = saved, let phone = await connectTcpip(address) { return phone }

        // The usual case: Wireless debugging picks a new port each time it turns on. Ask adb's
        // mDNS browser for a phone advertising adb on the LAN.
        for service in (try? await adb.mdnsServices()) ?? [] {
            guard (try? await adb.connect(host: service.host, port: service.port)) == true else { continue }
            store.saveAddress(service.host)
            let serial = "\(service.host):\(service.port)"
            let model = (try? await adb.devices())?.first { $0.serial == serial }?.model
            return PhoneEndpoint(serial: serial, transport: .wifi, model: model ?? "Phone")
        }

        // The Mac is on the phone's hotspot and the hotspot came back with a new subnet.
        // Android sends no mDNS across its own hotspot, but the phone is the Mac's router.
        if let address = await gateway(), address != saved, let phone = await connectTcpip(address) {
            store.saveAddress(address)
            return phone
        }

        throw PhoneLocatorError.noPhone
    }

    private func connectTcpip(_ address: String) async -> PhoneEndpoint? {
        guard (try? await adb.connect(host: address, port: Self.tcpipPort)) == true else { return nil }
        let serial = "\(address):\(Self.tcpipPort)"
        let model = (try? await adb.devices())?.first { $0.serial == serial }?.model
        return PhoneEndpoint(serial: serial, transport: .wifi, model: model ?? "Phone")
    }

    private func endpoint(_ device: AdbDevice) -> PhoneEndpoint {
        PhoneEndpoint(serial: device.serial, transport: device.transport, model: device.model ?? "Phone")
    }
}
