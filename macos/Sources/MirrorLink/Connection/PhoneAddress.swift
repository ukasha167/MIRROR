import Foundation

/// The phone's address in the network that it shares with this Mac.
package enum PhoneAddress {
    /// Picks the address a Mac on the same Wi-Fi can reach from `ip -f inet addr show`:
    /// ```
    /// 15: rmnet1: <POINTOPOINT,...> mtu 1500 ...
    ///     inet 10.3.196.177/32 scope global rmnet1
    /// 56: ap_br_wlan2: <BROADCAST,...> mtu 1500 ...
    ///     inet 10.69.128.46/24 brd 10.69.128.255 scope global ap_br_wlan2
    /// ```
    /// `wlan0` (the phone joined a Wi-Fi network) wins. Next comes the phone's own hotspot,
    /// for a Mac sharing the phone's mobile data: Pixel names it `ap_br_wlan2`, Samsung
    /// `swlan0`, others `ap0` or `softap0`. Cellular (`rmnet`) and loopback are skipped.
    package static func parse(_ output: String) -> String? {
        var interface: String?
        var best: (rank: Int, address: String)?
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let first = fields.first else { continue }
            if !line.hasPrefix(" "), first.hasSuffix(":"), fields.count >= 2 {
                // "56: ap_br_wlan2:" or "12: wlan1@if3:".
                interface = fields[1].split(separator: ":").first?.split(separator: "@").first.map(String.init)
                continue
            }
            guard first == "inet", fields.count >= 2,
                  let rank = wifiRank(interface),
                  let address = fields[1].split(separator: "/").first.map(String.init) else { continue }
            if best == nil || rank < best!.rank { best = (rank, address) }
        }
        return best?.address
    }

    /// 0 for the Wi-Fi client, 1 for a hotspot, nil for interfaces the Mac cannot use.
    /// Output without interface headers (a single `inet` line) counts as Wi-Fi.
    private static func wifiRank(_ interface: String?) -> Int? {
        guard let name = interface else { return 0 }
        if name == "wlan0" { return 0 }
        if name.contains("wlan") || name.hasPrefix("ap") || name.hasPrefix("softap") { return 1 }
        return nil
    }
}
