import Foundation
import MirrorLink

/// All that is known about the way to the phone at one moment. `ConnectScreen` turns it into what the user
/// reads. It holds no clock: `waited` says how long.
struct ConnectFacts: Equatable, Sendable {
    /// What the cable tells.
    enum Cable: Equatable, Sendable {
        case none
        /// A phone draws power and offers no USB debugging.
        case chargingOnly
        /// The question on the phone, "Allow USB debugging?", has no answer yet.
        case notAllowed
        /// Restarted and not unlocked since. Its storage is still encrypted, so nothing of ours can run.
        case neverUnlocked
        /// Its Android is older than Mirror needs.
        case tooOld
        case ready
        /// It offers USB debugging and adb does not list it. When the first exchange over USB fails, adb gives
        /// up on the phone until it is plugged in again.
        case lost
        /// Two phones or more. Mirror does not guess which one is meant.
        case several
    }

    /// The window's session.
    enum Session: Equatable, Sendable {
        /// None, and none on its way.
        case none
        case starting
        /// The phone made the display. The first picture is on its way.
        case opened
        case live
        /// The phone went silent.
        case broken
    }

    enum SetUp: Equatable, Sendable {
        case step(PairingStep)
        /// Paired. The first pictures are on their way.
        case pictures
        case done
        case failed(String)

        var isStep: Bool { if case .step = self { true } else { false } }
    }

    /// Where the phone was last seen, seen from this Mac's networks.
    enum Network: Equatable, Sendable {
        case unknown
        /// This Mac has no network.
        case offline
        case same
        case other
        /// This Mac uses the hotspot of an Android phone. Old addresses of the phone say nothing then.
        case hotspot
    }

    /// Why Mirror paused the session on its own.
    enum Pause: Equatable, Sendable {
        case locked
        case asleep
        case idle
        /// "Disconnect" in the phone's app or notification.
        case onPhone
    }

    /// Nil: no phone is paired.
    var phone: String?
    var lastSeen: Date?
    var cable = Cable.none
    var setUp: SetUp?
    /// The text of the QR code on the screen.
    var code: String?
    /// The set-up began with a QR code and not with the cable.
    var isByCode = false
    /// False after "Forget This Phone", until the cable was out: the same phone must not come back by itself.
    var pairsByItself = true

    /// The link answers, so a session can start.
    var isReachable = false
    var isSearching = false
    /// Why the last search found nothing.
    var failure: LinkFailure?
    var network = Network.unknown
    /// The cable showed a few minutes ago that the phone is in this Mac's network.
    var wasInThisNetwork = false

    var session = Session.none
    /// Sessions or starts of the helper that failed in a row.
    var failures = 0
    /// Since the user began to wait, or since the picture stopped.
    var waited = Duration.zero
    /// Why Mirror paused, or nil when not paused.
    var pause: Pause?
    /// Convenience view of `pause` for callers that treat lock as the default pause reason.
    var isPaused: Bool {
        get { pause != nil }
        set { pause = newValue ? (pause ?? .locked) : nil }
    }
    /// The Mac must confirm Touch ID or password before starting a session.
    var needsUnlock = false
    /// True while the authentication sheet is active.
    var isUnlocking = false
    /// Non-nil if authentication failed (nil on cancel).
    var unlockError: String?
    /// Something is wrong with this copy of Mirror, such as a missing file.
    var problem: String?

    static let mostFailures = 3
}

/// Whether the phone's last addresses lie in a network of this Mac.
struct MacNetworks: Equatable, Sendable {
    struct Range: Equatable, Sendable {
        let address: UInt32
        let mask: UInt32
    }

    var ranges: [Range]

    /// IPv4 networks of this Mac without loopback and VPN tunnels, which are point to point.
    static func current() -> MacNetworks {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return MacNetworks(ranges: []) }
        defer { freeifaddrs(first) }
        var ranges: [Range] = []
        for each in sequence(first: first, next: { $0?.pointee.ifa_next }) {
            guard let interface = each?.pointee, let address = ipv4(interface.ifa_addr), let mask = ipv4(interface.ifa_netmask) else { continue }
            let flags = Int32(bitPattern: interface.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, flags & IFF_POINTOPOINT == 0 else { continue }
            // 169.254: an interface that got no address, such as a Thunderbolt bridge.
            guard address >> 16 != 0xa9fe else { continue }
            ranges.append(Range(address: address, mask: mask))
        }
        return MacNetworks(ranges: ranges)
    }

    private static func ipv4(_ pointer: UnsafeMutablePointer<sockaddr>?) -> UInt32? {
        guard let pointer, pointer.pointee.sa_family == sa_family_t(AF_INET) else { return nil }
        return pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
    }

    static func number(_ address: String) -> UInt32? {
        var parsed = in_addr()
        return inet_pton(AF_INET, address, &parsed) == 1 ? UInt32(bigEndian: parsed.s_addr) : nil
    }

    func holds(_ address: String) -> Bool {
        guard let number = Self.number(address) else { return false }
        return ranges.contains { $0.mask != 0 && number & $0.mask == $0.address & $0.mask }
    }

    func place(of addresses: [String]) -> ConnectFacts.Network {
        if ranges.isEmpty { return .offline }
        let known = addresses.filter { Self.number($0) != nil }
        if known.isEmpty { return .unknown }
        return known.contains(where: holds) ? .same : .other
    }
}
