import CoreGraphics
import MirrorLink

/// Turns a pinch and a rotation on the trackpad into two phone fingers around the pointer.
///
/// macOS reports the two as separate gestures that may overlap: a running magnification (about 0.01 per event)
/// and degrees. Android has events for neither. Maps and photos follow two touching fingers.
///
/// Fingers that come too close or reach the edge of the display lift, and touch again with new room.
public struct TwoFingers: Sendable {
    public enum Gesture: Sendable { case pinch, rotation }
    public enum Phase: Sendable, Equatable { case began, changed, ended }

    /// Both fingers at once: they touch, move or lift.
    struct Step: Equatable {
        var action: TouchpadAction
        var first: CGPoint
        var second: CGPoint
    }

    /// Two ids no other input uses (the mouse is -1, the scroll finger -2).
    public static let pointerIds: (UInt64, UInt64) = (100, 101)

    public var screen: CGSize
    /// The phone display's dots per inch.
    public var density: CGFloat = 420

    private struct Touch {
        var center: CGPoint
        var span: CGFloat
        /// In radians, clockwise, 0 for two fingers side by side.
        var angle: CGFloat
    }

    private var open: Set<Gesture> = []
    var isOpen: Bool { !open.isEmpty }
    /// The pointer when the first of the gestures began.
    private var pointer = CGPoint.zero
    /// Nil until the first movement, which tells how much room the fingers need.
    private var touch: Touch?

    public init(screen: CGSize) { self.screen = screen }

    /// Android takes fingers closer than 27 mm for no pinch (`config_minScalingSpan`), and stops one that gets there.
    var least: CGFloat { min(density * 27 / 25.4, 0.6 * min(screen.width, screen.height)) }

    /// Android's detector starts when the span has changed by 16 dp, and ignores the movement until then.
    private var slop: CGFloat { density / 10 + 1 }

    /// `location` is the pointer in phone pixels; it is read only when a gesture begins. `amount` is the
    /// magnification, or the degrees against the clock.
    mutating func handle(_ gesture: Gesture, _ phase: Phase, location: CGPoint, amount: CGFloat) -> [Step] {
        switch phase {
        case .began:
            if open.isEmpty { pointer = location }
            open.insert(gesture)
            return change(gesture, amount)
        case .changed:
            return open.contains(gesture) ? change(gesture, amount) : []
        case .ended:
            open.remove(gesture)
            guard open.isEmpty else { return [] }
            return lift()
        }
    }

    private mutating func change(_ gesture: Gesture, _ amount: CGFloat) -> [Step] {
        guard amount != 0, amount.isFinite, screen.width > 1, screen.height > 1 else { return [] }
        let closes = gesture == .pinch && amount < 0
        var out: [Step] = []
        if touch == nil { out = place(gesture, closes: closes, angle: gesture == .pinch ? widestAngle : 0) }
        guard var next = touch else { return out }
        switch gesture {
        case .pinch: next.span *= max(0.1, 1 + amount)
        case .rotation: next.angle -= amount * .pi / 180
        }
        let room = room(around: next.center, at: next.angle)
        if next.span >= least, next.span <= room {
            touch = next
            return out + fingers(.move)
        }
        next.span = min(max(next.span, least), room)
        touch = next
        out += fingers(.move) + lift()
        return out + place(gesture, closes: closes, angle: next.angle)
    }

    private mutating func place(_ gesture: Gesture, closes: Bool, angle: CGFloat) -> [Step] {
        // Near an edge the fingers go around a point further in, so that they can turn all the way.
        let inset = 0.75 * least
        let center = CGPoint(x: min(max(pointer.x, inset), screen.width - 1 - inset),
                             y: min(max(pointer.y, inset), screen.height - 1 - inset))
        let room = room(around: center, at: angle)
        touch = Touch(center: center, span: min(room, least * (closes ? 4 : 1.2)), angle: angle)
        let down = fingers(.begin)
        guard gesture == .pinch, let span = touch?.span else { return down }
        // So that the content follows from the first step.
        let moved = closes ? max(span - slop, least) : min(span + slop, room)
        touch?.span = moved
        return down + fingers(.move)
    }

    private mutating func lift() -> [Step] {
        defer { touch = nil }
        return fingers(.end)
    }

    /// The axis with more room, so that a pinch goes further before the fingers have to lift.
    private var widestAngle: CGFloat {
        let across = min(pointer.x, screen.width - 1 - pointer.x), along = min(pointer.y, screen.height - 1 - pointer.y)
        return along > across ? .pi / 2 : 0
    }

    /// The widest span with both fingers on the display.
    private func room(around center: CGPoint, at angle: CGFloat) -> CGFloat {
        func reach(_ side: CGFloat, _ part: CGFloat) -> CGFloat { part < 1e-6 ? .infinity : side / part }
        return 2 * min(reach(min(center.x, screen.width - 1 - center.x), abs(cos(angle))),
                       reach(min(center.y, screen.height - 1 - center.y), abs(sin(angle))))
    }

    private func fingers(_ action: TouchpadAction) -> [Step] {
        guard let touch else { return [] }
        let x = cos(touch.angle) * touch.span / 2, y = sin(touch.angle) * touch.span / 2
        return [Step(action: action, first: CGPoint(x: touch.center.x - x, y: touch.center.y - y),
                     second: CGPoint(x: touch.center.x + x, y: touch.center.y + y))]
    }
}
