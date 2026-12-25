// Sizes, springs and curves are those of Android's back arrow: EdgePanelParams.kt, BackPanel.kt and
// BackPanelController.kt in SystemUI. Copyright (C) 2021-2023 The Android Open Source Project, Apache License 2.0,
// http://www.apache.org/licenses/LICENSE-2.0. Written new in Swift, without the fling.
import CoreGraphics

/// A value on a spring, with a mass of 1.
struct SpringValue: Equatable {
    private(set) var value: CGFloat
    /// Where it stands without a finger.
    private(set) var resting: CGFloat
    private var target: CGFloat
    private var speed: CGFloat = 0
    var spring = Spring(1500, 1)

    struct Spring: Equatable {
        let stiffness, damping: CGFloat
        init(_ stiffness: CGFloat, _ damping: CGFloat) { (self.stiffness, self.damping) = (stiffness, damping) }
    }

    init(_ value: CGFloat) { (self.value, resting, target) = (value, value, value) }

    mutating func snap(to place: CGFloat) { self = with(SpringValue(place)) }
    mutating func rest(at place: CGFloat) { (resting, target) = (place, place) }
    /// `part` of the way from the resting place to `end`. Below 0 and above 1 it goes farther.
    mutating func stretch(to end: CGFloat, by part: CGFloat) { target = resting + part * (end - resting) }
    mutating func push(_ newSpeed: CGFloat) { (target, speed) = (resting, newSpeed) }

    private func with(_ new: SpringValue) -> SpringValue {
        var new = new
        new.spring = spring
        return new
    }

    var isStill: Bool { abs(value - target) < 0.002 && abs(speed) < 0.05 }

    mutating func step(_ time: CGFloat) {
        guard !isStill else { return (value, speed) = (target, 0) }
        let pace = spring.stiffness.squareRoot(), offset = value - target
        if spring.damping < 1 {
            let wave = pace * (1 - spring.damping * spring.damping).squareRoot()
            let side = (spring.damping * pace * offset + speed) / wave
            let fade = exp(-spring.damping * pace * time), (sine, cosine) = (sin(wave * time), cos(wave * time))
            let now = fade * (offset * cosine + side * sine)
            speed = -spring.damping * pace * now + fade * wave * (side * cosine - offset * sine)
            value = target + now
        } else {
            let slope = speed + pace * offset, fade = exp(-pace * time)
            let now = (offset + slope * time) * fade
            speed = slope * fade - pace * now
            value = target + now
        }
    }
}

/// The back arrow of Android: a disc that comes out of the edge like a drop, snaps to a circle once it will go
/// back, stretches with the finger, and squeezes when it is let go. In dp, x grows away from the edge.
struct BackArrowMotion {
    enum Phase: Equatable {
        case gone
        /// Not far enough yet.
        case entering
        /// Letting go goes back.
        case armed
        /// The finger went back.
        case disarmed
        case committed, cancelled
    }

    /// One look. Nil: Android keeps what it was.
    private struct Look {
        var x: CGFloat?, scale: CGFloat?, pivot: CGFloat?
        var arrowLength: CGFloat?, arrowHeight: CGFloat?, arrowAlpha: CGFloat?
        var width: CGFloat?, height: CGFloat?, edgeCorner: CGFloat?, farCorner: CGFloat?, alpha: CGFloat?
    }

    private static let entry = Look(x: 4, scale: 0.98, pivot: 51, arrowLength: 8.6, arrowHeight: 5, arrowAlpha: 0,
                                    width: 0, height: 48, edgeCorner: 6, farCorner: 6, alpha: 1)
    private static let beforeArmed = Look(x: 4, scale: 0.98, pivot: 51, arrowLength: 8, arrowHeight: 5.6, arrowAlpha: 1,
                                          width: 51, height: 46, edgeCorner: 16, farCorner: 20, alpha: 1)
    private static let active = Look(x: 14, scale: 1, pivot: 48, arrowLength: 6.4, arrowHeight: 7.2, arrowAlpha: 1,
                                     width: 48, height: 48, edgeCorner: 24, farCorner: 24, alpha: 1)
    private static let stretched = Look(x: 18, arrowLength: 5.6, arrowHeight: 8, arrowAlpha: 1,
                                        width: 60, height: 48, edgeCorner: 24, farCorner: 24, alpha: 1)

    static let lineWidth: CGFloat = 4
    /// The way that stretches it completely.
    private static let longWay: CGFloat = 412
    private static let threshold: CGFloat = 16
    private static let arrowShows: CGFloat = 0.165
    /// How far it goes up and down with the finger, and how reluctantly.
    private static let highest: CGFloat = 110, rubber: CGFloat = 15
    /// Android's speeds here are in pixels, of a screen with this many for each dp.
    private static let pixels: CGFloat = 2.6

    private(set) var phase = Phase.gone
    private var armedAt: CGFloat = 0
    private var disarmedAt: CGFloat = 0

    private(set) var x = SpringValue(-48), y = SpringValue(0), scale = SpringValue(1), pivot = SpringValue(51)
    private(set) var arrowLength = SpringValue(8.6), arrowHeight = SpringValue(5), arrowAlpha = SpringValue(0)
    private(set) var width = SpringValue(0), height = SpringValue(48), alpha = SpringValue(1)
    private(set) var edgeCorner = SpringValue(6), farCorner = SpringValue(6)

    // MARK: - The finger

    /// `distance` and `up`: from where the finger came down.
    mutating func follow(distance: CGFloat, up: CGFloat, goesBack: Bool, display: CGFloat) {
        switch phase {
        case .gone, .committed, .cancelled: enter()
        default: break
        }
        if goesBack, phase != .armed {
            arm(at: distance)
        } else if !goesBack, phase == .armed {
            disarm(at: distance)
        }
        stretch(distance, min(display, Self.longWay))
        y.stretch(to: Self.highest, by: Curve.vertical(min(1, abs(up) / (Self.highest * Self.rubber))) * (up < 0 ? -1 : 1))
    }

    mutating func end(goesBack: Bool) {
        guard phase != .gone else { return }
        if goesBack {
            phase = .committed
            pivot.snap(to: width.value / 2)
            alpha.spring = .init(1400, 1)
            scale.spring = .init(5700, 1)
            scale.rest(at: 0.86)
            scale.push(3)
            alpha.rest(at: 0)
            arrowAlpha.snap(to: 1)
        } else {
            phase = .cancelled
            alpha.spring = .init(450, 1)
            rest(Self.entry)
            alpha.rest(at: 0)
        }
    }

    private mutating func enter() {
        self = BackArrowMotion()
        phase = .entering
        arrowLength.spring = .init(600, 0.4)
        arrowHeight.spring = .init(600, 0.4)
        arrowAlpha.spring = .init(2000, 0.6)
        x.spring = .init(800, 0.76)
        y.spring = .init(30000, 1)
        scale.spring = .init(120, 0.8)
        width.spring = .init(450, 0.65)
        height.spring = .init(1500, 0.45)
        farCorner.spring = .init(300, 0.5)
        edgeCorner.spring = .init(150, 0.5)
        rest(Self.entry)
    }

    private mutating func arm(at distance: CGFloat) {
        let speed: CGFloat = phase == .disarmed ? 4.7 : 4.5
        (phase, armedAt) = (.armed, distance)
        arrowLength.spring = .init(1500, 0.29)
        arrowHeight.spring = .init(1500, 0.29)
        x.spring = .init(1000, 0.8)
        scale.spring = .init(325, 0.55)
        width.spring = .init(850, 0.75)
        height.spring = .init(10000, 1)
        edgeCorner.spring = .init(2600, 0.855)
        farCorner.spring = .init(1200, 0.3)
        rest(Self.active)
        popOffEdge(speed)
    }

    private mutating func disarm(at distance: CGFloat) {
        (phase, disarmedAt) = (.disarmed, distance)
        popOffEdge(-1.5)
        arrowLength.spring = .init(100, 0.6)
        arrowHeight.spring = .init(100, 0.6)
        x.spring = .init(6000, 1)
        scale.spring = .init(120, 0.8)
        width.spring = .init(650, 1)
        height.spring = .init(1500, 0.45)
        edgeCorner.spring = .init(250, 0.5)
        farCorner.spring = .init(300, 1)
        rest(Self.entry)
    }

    private mutating func popOffEdge(_ speed: CGFloat) {
        scale.push(speed * -0.8)
        x.push(speed * 200 / Self.pixels)
    }

    private mutating func stretch(_ distance: CGFloat, _ longest: CGFloat) {
        switch phase {
        case .armed:
            let part = ((distance - armedAt) / longest).clamped(to: 0...1)
            let arrow = Curve.entryWidth(part)
            x.stretch(to: Self.stretched.x ?? 0, by: Curve.horizontal(part))
            width.stretch(to: Self.stretched.width ?? 0, by: Curve.activeWidth(part))
            arrowLength.stretch(to: Self.stretched.arrowLength ?? 0, by: arrow)
            arrowHeight.stretch(to: Self.stretched.arrowHeight ?? 0, by: arrow)
            setArrow(isShown: true)
        case .entering, .disarmed:
            // Taken back, it needs twice the way to come out again.
            let way = phase == .entering ? distance / Self.threshold : (distance - disarmedAt + 2 * Self.threshold) / (2 * Self.threshold)
            let part = way.clamped(to: 0...1), look = Self.beforeArmed
            let arrow = Curve.entryWidth(part)
            width.stretch(to: look.width ?? 0, by: max(0, arrow))
            height.stretch(to: look.height ?? 0, by: Curve.height(part))
            edgeCorner.stretch(to: look.edgeCorner ?? 0, by: Curve.edgeCorner(part))
            farCorner.stretch(to: look.farCorner ?? 0, by: Curve.farCorner(part))
            arrowLength.stretch(to: look.arrowLength ?? 0, by: arrow)
            arrowHeight.stretch(to: look.arrowHeight ?? 0, by: arrow)
            setArrow(isShown: part >= Self.arrowShows)
        case .gone, .committed, .cancelled: break
        }
    }

    private mutating func setArrow(isShown: Bool) {
        arrowAlpha.spring = isShown ? .init(180, 0.9) : .init(2000, 0.6)
        arrowAlpha.stretch(to: 1, by: isShown ? 1 : 0)
    }

    private mutating func rest(_ look: Look) {
        func set(_ value: inout SpringValue, _ place: CGFloat?) { if let place { value.rest(at: place) } }
        set(&x, look.x)
        set(&scale, look.scale)
        set(&pivot, look.pivot)
        set(&arrowLength, look.arrowLength)
        set(&arrowHeight, look.arrowHeight)
        set(&arrowAlpha, look.arrowAlpha)
        set(&width, look.width)
        set(&height, look.height)
        set(&edgeCorner, look.edgeCorner)
        set(&farCorner, look.farCorner)
        set(&alpha, look.alpha)
    }

    // MARK: - Time

    /// False when nothing moves any more.
    @discardableResult mutating func step(_ time: CGFloat) -> Bool {
        guard phase != .gone else { return false }
        x.step(time); y.step(time); scale.step(time); pivot.step(time)
        arrowLength.step(time); arrowHeight.step(time); arrowAlpha.step(time)
        width.step(time); height.step(time); alpha.step(time)
        edgeCorner.step(time); farCorner.step(time)
        if phase == .committed || phase == .cancelled, alpha.value < 0.01 {
            phase = .gone
            return false
        }
        return ![x, y, scale, pivot, arrowLength, arrowHeight, arrowAlpha, width, height, alpha, edgeCorner, farCorner].allSatisfy(\.isStill)
    }
}

/// Android's PathInterpolator: y of a Bezier curve from (0, 0) to (1, 1) at a given x.
private enum Curve {
    static func entryWidth(_ x: CGFloat) -> CGFloat { bezier(x, 0.19, 1.27, 0.71, 0.86) }
    static func activeWidth(_ x: CGFloat) -> CGFloat { bezier(x, 0.7, -0.24, 0.48, 1.21) }
    static func horizontal(_ x: CGFloat) -> CGFloat { bezier(x, 0.2, 1, 1, 1) }
    static func vertical(_ x: CGFloat) -> CGFloat { bezier(x, 0.5, 1.15, 0.41, 0.94) }
    static func farCorner(_ x: CGFloat) -> CGFloat { bezier(x, 0.03, 0.19, 0.14, 1.09) }
    static func edgeCorner(_ x: CGFloat) -> CGFloat { bezier(x, 0, 1.11, 0.85, 0.84) }
    static func height(_ x: CGFloat) -> CGFloat { bezier(x, 1, 0.05, 0.9, -0.29) }

    private static func bezier(_ x: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) -> CGFloat {
        guard x > 0, x < 1 else { return x <= 0 ? 0 : 1 }
        func at(_ t: CGFloat, _ first: CGFloat, _ second: CGFloat) -> CGFloat {
            3 * (1 - t) * (1 - t) * t * first + 3 * (1 - t) * t * t * second + t * t * t
        }
        var (low, high) = (CGFloat(0), CGFloat(1))
        for _ in 0..<20 {
            let middle = (low + high) / 2
            if at(middle, x1, x2) < x { low = middle } else { high = middle }
        }
        return at((low + high) / 2, y1, y2)
    }
}
