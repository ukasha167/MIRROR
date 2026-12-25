import CoreGraphics

/// The bar at the bottom, moved by the mouse or by two fingers. The app follows and gets smaller, as on an iPhone. In
/// points and seconds, y grows upwards.
struct HomeDrag {
    enum End: Equatable { case nothing, home, recents }

    /// Less than this is a click.
    static let start: CGFloat = 5
    /// Less than this goes back, unless the hand is quick.
    static let least: CGFloat = 32
    /// Points a second.
    static let quick: CGFloat = 320
    /// A slower hand stands still.
    static let slow: CGFloat = 90
    /// A hand that rests this long up there brings the App Switcher.
    static let rest = 0.16
    /// A press this long on the bar does the same.
    static let press = 0.4
    private static let still: CGFloat = 5

    private var speed = HandSpeed()
    private(set) var offset = CGVector.zero
    private var restsSince: (time: Double, offset: CGVector)?
    private(set) var isDrag = false
    /// The App Switcher is there. Only a quick hand still goes Home.
    private(set) var hasRested = false

    init() { speed.moved(to: .zero, at: 0) }

    /// `offset`: from where the hand began.
    mutating func move(to offset: CGVector, at time: Double) {
        speed.moved(to: offset, at: time)
        self.offset = offset
        if hypot(offset.dx, offset.dy) >= Self.start { isDrag = true }
        if let rests = restsSince, hypot(offset.dx - rests.offset.dx, offset.dy - rests.offset.dy) <= Self.still { return }
        restsSince = (time, offset)
    }

    /// True once: the hand stands still up there.
    mutating func rests(at time: Double) -> Bool {
        guard !hasRested, let restsSince, offset.dy >= Self.least, time - restsSince.time >= Self.rest else { return false }
        hasRested = true
        return true
    }

    func speed(at time: Double) -> CGVector { speed.at(time) }

    func end(at time: Double) -> End {
        guard isDrag else { return .home }
        let up = speed.at(time).dy
        if up > Self.quick { return .home }
        if up < -Self.quick || offset.dy < Self.least { return .nothing }
        return hasRested || up < Self.slow ? .recents : .home
    }

    /// Where the app goes. A quarter of the way up it is where the App Switcher shows it, so nothing moves when the
    /// other cards come in.
    static func place(_ offset: CGVector, in size: CGSize) -> CGRect {
        let whole = CGRect(origin: .zero, size: size)
        let up = max(0, offset.dy)
        guard size.height > 0, up > 0 else { return whole }
        let scale = 1 / (1 + 2 * up / size.height)
        let (width, height) = (size.width * scale, size.height * scale)
        return CGRect(x: (size.width - width) / 2 + offset.dx * min(1, up / 60), y: up * 0.7, width: width, height: height)
    }
}
