import AppKit
import QuartzCore

/// While files hang over the window the phone comes up a little, with a deeper shadow. Only layers change, so clicks and
/// drops count in the phone's own place.
@MainActor
final class PictureLift {
    enum Zone { case picture, frame }

    private static let scale: CGFloat = 1.015
    /// AppKit leaves one part of the window before it enters the next. That is no new visit.
    private static let sameVisit = 0.3

    private let picture: NSView
    /// How far the picture may grow before the window's edge cuts it.
    var room: () -> CGSize = { .zero }
    var reducesMotion: () -> Bool
    var onChange: (Bool) -> Void = { _ in }
    /// Tests replace both.
    var tick: () -> Void = { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    var now: () -> Double = CACurrentMediaTime
    private var zones: Set<Zone> = []
    private var leftAt = -Double.infinity

    var isUp: Bool { !zones.isEmpty }

    init(_ picture: NSView, reducesMotion: @escaping () -> Bool) { (self.picture, self.reducesMotion) = (picture, reducesMotion) }

    func set(_ zone: Zone, _ isOver: Bool) {
        let was = isUp
        if isOver { zones.insert(zone) } else { zones.remove(zone) }
        guard was != isUp else { return }
        if isUp, now() - leftAt > Self.sameVisit { tick() }
        if !isUp { leftAt = now() }
        move()
        onChange(isUp)
    }

    /// The scale that the window has room for.
    var most: CGFloat {
        let size = picture.bounds.size, room = room()
        guard size.width > 0, size.height > 0 else { return 1 }
        return max(1, min(Self.scale, 1 + 2 * room.width / size.width, 1 + 2 * room.height / size.height))
    }

    private func move() {
        guard let layer = picture.layer, !reducesMotion() || layer.animation(forKey: "lift") != nil else { return }
        let spring = CASpringAnimation(perceptualDuration: 0.3, bounce: 0.15)
        spring.keyPath = "transform"
        spring.fromValue = layer.presentation()?.transform ?? CATransform3DIdentity
        spring.toValue = isUp ? grown(most) : CATransform3DIdentity
        spring.duration = spring.settlingDuration
        // The layer itself stays as it is: AppKit reads its frame.
        if isUp { (spring.fillMode, spring.isRemovedOnCompletion) = (.forwards, false) }
        layer.add(spring, forKey: "lift")
    }

    /// AppKit's layers grow from their lower left corner.
    private func grown(_ scale: CGFloat) -> CATransform3D {
        let size = picture.bounds.size
        return CATransform3DScale(CATransform3DMakeTranslation(size.width * (1 - scale) / 2, size.height * (1 - scale) / 2, 0), scale, scale, 1)
    }
}
