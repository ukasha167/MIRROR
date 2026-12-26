import CoreGraphics

/// Keeps a scroll that starts close to one axis on that axis, until it clearly turns away.
struct ScrollLane: Sendable {
    enum Axis { case undecided, sideways, upright, free }

    /// Phone pixels before the axis is decided. Android waits longer than this before it scrolls.
    static let decision: CGFloat = 8
    /// The tangent of 35 degrees: a scroll closer than that to an axis keeps to it.
    private static let slant: CGFloat = 0.7

    private(set) var axis = Axis.undecided
    /// Everything the fingers moved since they came down.
    private var travel = CGVector.zero

    /// The part of `delta` along the axis of this scroll. Nil while the axis is open: the movement so
    /// far then comes with the next step.
    mutating func step(_ delta: CGVector) -> CGVector? {
        travel = CGVector(dx: travel.dx + delta.dx, dy: travel.dy + delta.dy)
        let across = abs(travel.dx), along = abs(travel.dy)
        var step = delta
        if axis == .undecided {
            guard max(across, along) >= Self.decision else { return nil }
            axis = along <= across * Self.slant ? .sideways : across <= along * Self.slant ? .upright : .free
            step = travel
        } else if (axis == .sideways && along > across) || (axis == .upright && across > along) {
            axis = .free
        }
        switch axis {
        case .sideways: return CGVector(dx: step.dx, dy: 0)
        case .upright: return CGVector(dx: 0, dy: step.dy)
        case .undecided, .free: return step
        }
    }
}
