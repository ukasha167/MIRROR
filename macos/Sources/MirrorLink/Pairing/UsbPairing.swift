import Foundation

/// The programs that Mirror puts on the phone, from the app's bundle.
public struct HelperFiles: Sendable {
    let helper: Data
    let scrcpyServer: Data
    /// What `start` reports as `version` when the phone runs this helper.
    let version: String

    public init(helper: Data, scrcpyServer: Data, version: String) {
        self.helper = helper
        self.scrcpyServer = scrcpyServer
        self.version = version
    }
}

/// What pairing is doing, for ticks on the screen.
public enum PairingStep: Equatable, Sendable { case installing, pairing }

/// Pairs a phone on the cable, and starts the helper of a paired one.
public struct UsbPairing: Sendable {
    private static let folder = "/data/local/tmp/mirror-helper/"
    private static let program = "CLASSPATH=\(folder)helper.jar app_process / dev.mirror.helper.Main"

    let adb: any AdbBridge
    private let files: HelperFiles

    public init(adb: any AdbBridge, files: HelperFiles) {
        self.adb = adb
        self.files = files
    }

    /// Exchanges certificates and saves the phone. Pairing again replaces the old pairing. A phone without a cable
    /// has another name in adb's list, and `serial` is the one that it has on the cable.
    public func pair(
        _ phone: AttachedPhone, serial: String? = nil, store: any PairingStore, onStep: @Sendable (PairingStep) -> Void = { _ in }
    ) async throws -> PairedPhone {
        let identity = try await store.identityOrNew()
        onStep(.installing)
        try await install(serial: phone.serial)
        onStep(.pairing)
        try await adb.push(identity.certificate, to: Self.folder + "mac.crt", serial: phone.serial)
        let answer = try await startHelper(serial: phone.serial)
        let paired = PairedPhone(
            serial: serial ?? phone.serial, model: phone.model ?? "Phone", certificate: answer.certificate,
            port: answer.port, lastSeen: Date()
        )
        try await store.save(paired)
        return paired
    }

    /// Makes sure that this Mac's version of the helper runs, and returns its port. Installs it when
    /// the phone has none or another build. `name` is adb's name for a phone without a cable.
    func ensureHelper(for phone: PairedPhone, at name: String? = nil) async throws -> UInt16 {
        let serial = name ?? phone.serial
        var answer = try? await startHelper(serial: serial)
        // A cancelled start has no answer either, and must not install anything.
        try Task.checkCancellation()
        if answer?.version != files.version {
            try await install(serial: serial)
            answer = try await startHelper(serial: serial)
        }
        guard let answer else { throw PairingFailure.helper("no answer") }
        guard answer.certificate == phone.certificate else {
            throw PairingFailure.otherCertificate(
                expected: shortFingerprint(phone.certificate), actual: shortFingerprint(answer.certificate)
            )
        }
        return answer.port
    }

    /// Ends every session and the helper, and deletes all its files on the phone, the pairing included.
    public func remove(serial: String) async throws {
        let folder = Self.folder.dropLast()
        let output = try await adb.run(
            "\(Self.program) forget; rm -rf \(folder); [ -e \(folder) ] && echo left", serial: serial)
        let lines = output.split(whereSeparator: \.isNewline)
        if lines.last == "left" { throw PairingFailure.helper("its folder is still on the phone") }
        if let error = lines.last(where: { $0.hasPrefix("{\"error\"") }) { throw PairingFailure.helper(String(error.prefix(300))) }
    }

    /// What the phone looks like. Needs a helper on the phone, but none that runs.
    public func look(serial: String) async throws -> PhoneLook {
        try PhoneLook(output: try await adb.run("\(Self.program) look", serial: serial))
    }

    private func install(serial: String) async throws {
        try await adb.push(files.helper, to: Self.folder + "helper.jar", serial: serial)
        try await adb.push(files.scrcpyServer, to: Self.folder + "scrcpy-server", serial: serial)
    }

    private func startHelper(serial: String) async throws -> HelperAnswer {
        try HelperAnswer(output: try await adb.run("\(Self.program) start", serial: serial))
    }
}
