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
        /// It goes back when the fingers lift this far from the edge or farther.
        case back(CGFloat)
    }

    static let zone: CGFloat = 32
    static let decision: CGFloat = 8
    /// How far the arrow has to come out.
    static let needed: CGFloat = 56

    let edge: Edge
    private(set) var travel = CGVector.zero
    private(set) var isBack = false

    /// Nil when `x` is not near an edge.
    init?(x: CGFloat, width: CGFloat) {
        if x < Self.zone { edge = .left } else if x > width - Self.zone { edge = .right } else { return nil }
    }

    private var inward: CGFloat { edge == .left ? travel.dx : -travel.dx }
    /// The user swiped far enough and not back again.
    var goesBack: Bool { isBack && inward >= Self.needed }

    mutating func move(_ step: CGVector) -> Step {
        travel = CGVector(dx: travel.dx + step.dx, dy: travel.dy + step.dy)
        if isBack { return .back(max(0, inward)) }
        guard max(abs(travel.dx), abs(travel.dy)) >= Self.decision else { return .wait }
        guard inward > abs(travel.dy) else { return .pass }
        isBack = true
        return .back(inward)
    }
}

/// What the window draws of a swipe back.
public enum BackSwipe: Equatable, Sendable {
    /// `distance`: how far the fingers went. `y`: from the top of the view. In points.
    case moved(fromLeft: Bool, distance: CGFloat, y: CGFloat)
    case ended(goesBack: Bool)

    /// From here on it goes back when the fingers lift.
    public static let needed = EdgeSwipe.needed
}
