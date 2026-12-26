import AppKit

/// How an app on the phone scrolls. Without a choice of the user it scrolls as every window on this Mac.
/// Mirror's own Home, App Switcher and swipe back always follow the fingers.
public struct ScrollSettings: Equatable, Sendable {
    public enum Direction: String, CaseIterable, Sendable {
        /// What System Settings says for this Mac.
        case mac
        /// The content follows the fingers.
        case natural
        /// The content goes against the fingers.
        case reversed
    }

    public static let directionKey = "Scroll.direction"
    public static let speedKey = "Scroll.speed"
    /// Times the Mac's own speed.
    public static let speeds: ClosedRange<Double> = 0.5...2

    public var direction: Direction
    public var speed: Double

    public init(direction: Direction = .mac, speed: Double = 1) {
        self.direction = direction
        // The defaults may hold anything.
        self.speed = speed.isFinite ? min(max(speed, Self.speeds.lowerBound), Self.speeds.upperBound) : 1
    }

    public static func load(from defaults: UserDefaults = .standard) -> ScrollSettings {
        ScrollSettings(direction: defaults.string(forKey: directionKey).flatMap(Direction.init) ?? .mac,
                       speed: defaults.object(forKey: speedKey) as? Double ?? 1)
    }

    /// How far the content goes. `hand` is the way of the fingers. `isNatural`: the Mac lets content follow them.
    func content(_ hand: CGVector, isNatural: Bool) -> CGVector {
        let follows = switch direction {
        case .mac: isNatural
        case .natural: true
        case .reversed: false
        }
        let scale = follows ? speed : -speed
        return CGVector(dx: hand.dx * scale, dy: hand.dy * scale)
    }
}

extension NSEvent {
    /// The way of the fingers, whichever way the Mac scrolls. In a flipped view, so down is positive.
    var hand: CGVector {
        let sign: CGFloat = isDirectionInvertedFromDevice ? 1 : -1
        return CGVector(dx: scrollingDeltaX * sign, dy: scrollingDeltaY * sign)
    }
}
