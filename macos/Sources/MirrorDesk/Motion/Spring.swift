import CoreGraphics
import Foundation

/// A number that moves to its target like a weight on a spring. It keeps its speed when the target changes, so an
/// animation can turn around at any moment without a jump, and go on from the speed of a hand.
struct Spring: Equatable {
    var value: CGFloat
    var velocity: CGFloat = 0
    var target: CGFloat
    /// Seconds of one swing without damping. A smaller one is faster.
    var response: CGFloat
    /// 1: no overshoot. Less than 1 swings over the target a little.
    var damping: CGFloat

    init(_ value: CGFloat, response: CGFloat = 0.35, damping: CGFloat = 1) {
        (self.value, target, self.response, self.damping) = (value, value, response, damping)
    }

    /// At `value` at once, without a movement.
    mutating func set(_ value: CGFloat) { (self.value, target, velocity) = (value, value, 0) }

    mutating func aim(_ target: CGFloat, response: CGFloat? = nil, damping: CGFloat? = nil, velocity: CGFloat? = nil) {
        self.target = target
        if let response { self.response = response }
        if let damping { self.damping = damping }
        if let velocity { self.velocity = velocity }
    }

    /// The exact solution, so the result does not depend on how long the steps are.
    mutating func step(_ time: CGFloat) {
        guard time > 0, value != target || velocity != 0 else { return }
        let speed = 2 * .pi / max(response, 0.01), away = value - target
        if damping >= 1 {
            let push = velocity + speed * away, fall = exp(-speed * time)
            value = target + (away + push * time) * fall
            velocity = (push - speed * (away + push * time)) * fall
        } else {
            let swing = speed * (1 - damping * damping).squareRoot(), fall = exp(-damping * speed * time)
            let (wave, slope) = (cos(swing * time), sin(swing * time))
            let start = velocity
            value = target + fall * (away * wave + (start + damping * speed * away) / swing * slope)
            velocity = fall * (start * wave - (speed * speed * away + damping * speed * start) / swing * slope)
        }
    }

    /// Nobody would see the rest of the way.
    func rests(within distance: CGFloat) -> Bool { abs(value - target) <= distance && abs(velocity) <= distance * 20 }

    /// Ends the movement when it rests. True when it did.
    mutating func settle(within distance: CGFloat) -> Bool {
        guard rests(within: distance) else { return false }
        set(target)
        return true
    }
}

/// How fast a hand moves, from its last few places. The last event of a gesture often has no movement, so the
/// speed counts over a short time.
struct HandSpeed {
    static let time = 0.09
    private var points: [(time: Double, place: CGVector)] = []

    mutating func moved(to place: CGVector, at time: Double) {
        points.append((time, place))
        points.removeAll { $0.time < time - Self.time }
    }

    /// Points a second. Zero for a hand that rested before it left.
    func at(_ time: Double) -> CGVector {
        guard let first = points.first, let last = points.last, last.time > first.time, time - last.time < Self.time else { return .zero }
        let seconds = max(last.time, time) - first.time
        return CGVector(dx: (last.place.dx - first.place.dx) / seconds, dy: (last.place.dy - first.place.dy) / seconds)
    }
}

/// 0 below `start`, 1 above `end`, and a soft curve between them. `start` may be the larger one.
func ramp(_ value: CGFloat, from start: CGFloat, to end: CGFloat) -> CGFloat {
    guard start != end else { return value >= end ? 1 : 0 }
    let share = min(max((value - start) / (end - start), 0), 1)
    return share * share * (3 - 2 * share)
}

func mix(_ a: CGFloat, _ b: CGFloat, _ share: CGFloat) -> CGFloat { a + (b - a) * share }

func mix(_ a: CGRect, _ b: CGRect, _ share: CGFloat) -> CGRect {
    CGRect(x: mix(a.minX, b.minX, share), y: mix(a.minY, b.minY, share),
           width: mix(a.width, b.width, share), height: mix(a.height, b.height, share))
}
