import Foundation

/// The same work on a phone that adb reaches without a cable.
extension UsbPairing {
    /// Android 14, as Android counts its versions.
    private static let oldestAndroid = 34

    /// Saves the phone under the serial that it has on the cable, so that the cable finds it too.
    package func pairWireless(
        _ phone: AttachedPhone, store: any PairingStore, onStep: @Sendable (PairingStep) -> Void
    ) async throws {
        let version = try await adb.run("getprop ro.build.version.sdk", serial: phone.serial).trimmingCharacters(in: .whitespacesAndNewlines)
        if let number = Int(version), number < Self.oldestAndroid { throw PairingFailure.oldAndroid(number) }
        guard let serial = try await serial(of: phone.serial) else {
            throw PairingFailure.badAnswer(expected: "the phone's serial number", actual: "")
        }
        _ = try await pair(phone, serial: serial, store: store, onStep: onStep)
    }

    /// The serial that the same phone has on the cable. Nil when the phone does not tell.
    ///
    /// The name is `adb-SER1-AbCdEf._adb-tls-connect._tcp` or `192.0.2.44:37155`. A serial can hold a dash and the
    /// second form holds none, so this asks the phone.
    func serial(of name: String) async throws -> String? {
        let answer = try await adb.run("getprop ro.serialno", serial: name).trimmingCharacters(in: .whitespacesAndNewlines)
        return answer.isEmpty ? nil : answer
    }
}
