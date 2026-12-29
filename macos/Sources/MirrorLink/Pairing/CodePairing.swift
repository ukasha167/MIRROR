import Foundation

/// The secret behind one QR code. The phone reads it under "Pair device with QR code" in Wireless debugging, and then
/// announces itself under `name` for whoever knows the `password`.
public struct PairingCode: Equatable, Sendable {
    let name: String
    let password: String

    /// Android's own form. Letters and digits only, because `;` and `:` would end a field.
    public var text: String { "WIFI:T:ADB;S:\(name);P:\(password);;" }

    init(name: String, password: String) { (self.name, self.password) = (name, password) }

    public init() { self.init(name: "mirror-" + Self.random(8), password: Self.random(16)) }

    /// From the system's secure generator, about 95 bits for 16 characters.
    private static func random(_ count: Int) -> String {
        let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz0123456789")
        return String((0..<count).map { _ in letters.randomElement() ?? "x" })
    }
}

/// Something that adb found in the network.
public struct AdbService: Equatable, Sendable {
    enum Kind: String, Sendable { case pairing = "_adb-tls-pairing._tcp", wireless = "_adb-tls-connect._tcp" }

    let name: String
    let kind: Kind
    /// Host and port.
    let address: String

    /// Reads adb's list, for example:
    /// ```
    /// mirror-AbCdEfGh	_adb-tls-pairing._tcp	192.0.2.44:41234
    /// adb-SER1-AbCdEf	_adb-tls-connect._tcp	192.0.2.44:37155
    /// ```
    static func list(_ text: String) -> [AdbService] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard fields.count >= 3, let kind = Kind(rawValue: fields[1]), fields[2].contains(":") else { return nil }
            return AdbService(name: fields[0], kind: kind, address: fields[2])
        }
    }
}

/// Lets adb in on a phone without a cable, with a QR code. After that `UsbPairing` can do its work there.
package struct CodePairing: Sendable {
    /// Scanning takes the user a while. After it, every step is quick.
    static let scanLimit = Duration.seconds(300)
    static let stepLimit = Duration.seconds(30)

    let adb: any AdbBridge
    let clock: any LinkClock

    package init(adb: any AdbBridge, clock: any LinkClock) { (self.adb, self.clock) = (adb, clock) }

    /// Waits until the phone has read the code. Returns the phone under the name that adb has for it. `found` runs
    /// when the phone has read the code.
    package func connect(_ code: PairingCode, found: @Sendable () -> Void) async throws -> AttachedPhone {
        let place = try await first(Self.scanLimit, "a phone that scans the code") {
            $0.kind == .pairing && $0.name == code.name ? $0.address : nil
        }
        found()
        let name = try await adb.pair(at: place, password: code.password)
        // adb often connects by itself now. Asking again does no harm.
        let address = try await first(Self.stepLimit, "Wireless debugging of the phone") {
            $0.kind == .wireless && $0.name == name ? $0.address : nil
        }
        try await adb.connect(to: address)
        return try await withDeadline(Self.stepLimit, clock, else: .silent(waitingFor: "the phone in adb's list", after: Self.stepLimit)) { [adb] in
            for try await list in adb.phones() {
                if let phone = list.first(where: { $0.state == "device" && ($0.serial == address || $0.serial.hasPrefix(name + ".")) }) { return phone }
            }
            throw CancellationError()
        }
    }

    private func first(
        _ limit: Duration, _ waitingFor: String, _ choose: @escaping @Sendable (AdbService) -> String?
    ) async throws -> String {
        try await withDeadline(limit, clock, else: .silent(waitingFor: waitingFor, after: limit)) { [adb] in
            for try await list in adb.services() {
                if let found = list.lazy.compactMap(choose).first { return found }
            }
            throw CancellationError()
        }
    }
}
