import CoreGraphics

/// Which icon an arrow key goes to. y grows upwards.
enum HomeFocus {
    enum Direction { case left, right, up, down }

    /// The key codes of the arrows.
    static func direction(_ keyCode: UInt16) -> Direction? {
        switch keyCode {
        case 123: .left
        case 124: .right
        case 125: .down
        case 126: .up
        default: nil
        }
    }

    /// The nearest place in that direction. Left and right stay in the row. Nil: there is none.
    static func next(from start: CGRect, _ direction: Direction, among places: [String: CGRect]) -> String? {
        var best: (key: String, distance: CGFloat)?
        for (key, place) in places {
            let (dx, dy) = (place.midX - start.midX, place.midY - start.midY)
            let (along, aside) = switch direction {
            case .left: (-dx, abs(dy))
            case .right: (dx, abs(dy))
            case .up: (dy, abs(dx))
            case .down: (-dy, abs(dx))
            }
            guard along > 1, direction == .up || direction == .down || aside < start.height / 2 else { continue }
            // The next row counts more than the same column.
            let distance = direction == .up || direction == .down ? along * 4 + aside : along
            if distance < best?.distance ?? .infinity { best = (key, distance) }
        }
        return best?.key
    }

    /// Rows from the top, and in a row from the left.
    static func inOrder(_ places: [String: CGRect]) -> [String] {
        places.sorted { a, b in
            abs(a.value.midY - b.value.midY) > min(a.value.height, b.value.height) / 2 ? a.value.midY > b.value.midY : a.value.midX < b.value.midX
        }.map(\.key)
    }
}
