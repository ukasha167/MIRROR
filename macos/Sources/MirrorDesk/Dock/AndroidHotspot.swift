import MirrorLink

/// Whether this Mac uses the hotspot of an Android phone.
///
/// Android's DHCP server says so itself, with the vendor option "ANDROID_METERED", as long as the hotspot counts as
/// metered. That is the default. macOS leaves the option out of its dynamic store, so this asks `ipconfig`.
enum AndroidHotspot {
    static func isJoined(
        interfaces: [String] = GatewayFinder.interfaces(), runner: any CommandRunning = ProcessCommandRunner()
    ) async -> Bool {
        for interface in interfaces {
            let answer = try? await runner.run("/usr/sbin/ipconfig", ["getpacket", interface])
            if let answer, isAndroid(answer.stdout) { return true }
        }
        return false
    }

    /// Reads the lease as `ipconfig getpacket` prints it:
    /// ```
    /// router (ip_mult): {10.0.0.1}
    /// vendor_specific (opaque):
    /// 0000  41 4e 44 52 4f 49 44 5f  4d 45 54 45 52 45 44     ANDROID_METERED
    /// ```
    static func isAndroid(_ lease: String) -> Bool {
        let lines = lease.split(whereSeparator: \.isNewline)
        guard let option = lines.firstIndex(where: { $0.hasPrefix("vendor_specific") }) else { return false }
        return lines[(option + 1)...].first?.contains("ANDROID_METERED") ?? false
    }
}
