import CoreGraphics

/// The bar at the bottom, dragged by the mouse. The app follows and gets smaller. In points and seconds, y grows
/// upwards.
struct HomeDrag {
    enum End: Equatable { case nothing, home }

    /// Less than this is a click.
    static let start: CGFloat = 5
    /// The way up after which it goes Home, or half of it with a quick hand.
    static let needed: CGFloat = 90
    static let quick: CGFloat = 400
    /// A hand that rests this long up there opens the App Switcher.
    static let rest = 0.3
    private static let still: CGFloat = 4
    private static let speedTime = 0.08

    private var points: [(time: Double, offset: CGVector)] = [(0, .zero)]
    private var restsSince: (time: Double, offset: CGVector)?
    private(set) var isDrag = false

    private var offset: CGVector { points.last?.offset ?? .zero }

    /// `offset`: from where the mouse went down.
    mutating func move(to offset: CGVector, at time: Double) {
        points.append((time, offset))
        points.removeAll { $0.time < time - Self.speedTime }
        if hypot(offset.dx, offset.dy) >= Self.start { isDrag = true }
        if let rests = restsSince, hypot(offset.dx - rests.offset.dx, offset.dy - rests.offset.dy) <= Self.still { return }
        restsSince = (time, offset)
    }

    func rests(at time: Double) -> Bool {
        guard let restsSince, offset.dy >= Self.needed else { return false }
        return time - restsSince.time >= Self.rest
    }

    /// Upwards, in points a second.
    private func speed(at time: Double) -> CGFloat {
        guard let first = points.first, time > first.time, time - first.time < 2 * Self.speedTime else { return 0 }
        return (offset.dy - first.offset.dy) / (time - first.time)
    }

    func end(at time: Double) -> End {
        guard isDrag else { return .home }
        let speed = speed(at: time)
        return offset.dy >= Self.needed && speed > -Self.quick || offset.dy >= Self.needed / 2 && speed > Self.quick ? .home : .nothing
    }

    /// Where the app goes: its size, and the way of its lower left corner.
    static func place(_ offset: CGVector, in size: CGSize) -> (scale: CGFloat, move: CGVector) {
        guard size.height > 0 else { return (1, .zero) }
        let up = max(0, offset.dy)
        let scale = max(0.35, 1 - 0.7 * up / size.height)
        return (scale, CGVector(dx: size.width * (1 - scale) / 2 + (up > 0 ? offset.dx * 0.6 : 0), dy: up * 0.6))
    }
}
