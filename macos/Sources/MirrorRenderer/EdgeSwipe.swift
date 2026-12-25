import CoreGraphics

/// Android's swipe back from the left or right edge, in points. It begins like any touch near the edge, and
/// only its first movement tells which of the two it is.
struct EdgeSwipe {
    enum Edge: Sendable { case left, right }

    enum Step: Equatable {
        /// Not known yet.
        case wait
        /// It is for the app.
        case pass
        /// It is a swipe back. How far the fingers went inwards.
        case back(CGFloat)
    }

    static let zone: CGFloat = 32
    static let decision: CGFloat = 8
    /// From here on it goes back when the fingers lift. This and the next are Android's.
    static let needed: CGFloat = 16
    /// So far back from the farthest point takes it back, and so far on again makes it go back.
    static let turn: CGFloat = 32

    let edge: Edge
    private(set) var travel = CGVector.zero
    private(set) var isBack = false
    /// The user swiped far enough and not back again.
    private(set) var goesBack = false
    /// The farthest point since then, or the nearest since it was taken back.
    private var turned: CGFloat = 0

    /// Nil when `x` is not near an edge.
    init?(x: CGFloat, width: CGFloat) {
        if x < Self.zone { edge = .left } else if x > width - Self.zone { edge = .right } else { return nil }
    }

    private var inward: CGFloat { edge == .left ? travel.dx : -travel.dx }

    mutating func move(_ step: CGVector) -> Step {
        travel = CGVector(dx: travel.dx + step.dx, dy: travel.dy + step.dy)
        if isBack { return back() }
        guard max(abs(travel.dx), abs(travel.dy)) >= Self.decision else { return .wait }
        guard inward > abs(travel.dy) else { return .pass }
        isBack = true
        return back()
    }

    private mutating func back() -> Step {
        if goesBack {
            turned = max(turned, inward)
            if inward < Self.needed || turned - inward >= Self.turn { (goesBack, turned) = (false, inward) }
        } else {
            let isFirst = turned == 0
            if !isFirst { turned = min(turned, inward) }
            if inward >= Self.needed, isFirst || inward - turned >= Self.turn { (goesBack, turned) = (true, inward) }
        }
        return .back(max(0, inward))
    }
}

/// What the window draws of a swipe back.
public enum BackSwipe: Equatable, Sendable {
    /// `distance`: how far the fingers went. `y`: from the top of the view. In points.
    /// `goesBack`: it will when the fingers lift now.
    case moved(fromLeft: Bool, distance: CGFloat, y: CGFloat, goesBack: Bool)
    case ended(goesBack: Bool)
}
