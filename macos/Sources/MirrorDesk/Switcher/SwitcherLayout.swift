import CoreGraphics

/// Where the cards of the App Switcher are, in a view whose origin is at the bottom left. The cards are in
/// one row, front app first, and have the shape of the display. A long row scrolls.
struct SwitcherLayout: Equatable {
    static let gap: CGFloat = 28
    static let margin: CGFloat = 36
    /// Icon and name above the picture.
    static let header: CGFloat = 40

    let bounds: CGSize
    let card: CGSize

    /// `count` decides the size. Keep the layout while cards go away, so that the others stay as large
    /// as they are.
    init(bounds: CGSize, count: Int) {
        self.bounds = bounds
        let share: CGFloat = switch count {
        case ...2: 0.42
        case 3: 0.29
        default: 0.26
        }
        card = CGSize(width: max(40, (bounds.width * share).rounded()), height: max(40, (bounds.height * share).rounded()))
    }

    private func rowWidth(_ count: Int) -> CGFloat {
        CGFloat(count) * card.width + CGFloat(max(0, count - 1)) * Self.gap
    }

    /// How far the row can move to the left.
    func scrollRange(_ count: Int) -> ClosedRange<CGFloat> {
        0...max(0, rowWidth(count) + 2 * Self.margin - bounds.width)
    }

    /// The picture's place. The header is above it.
    func frame(_ index: Int, of count: Int, scroll: CGFloat) -> CGRect {
        let free = bounds.width - rowWidth(count)
        let start = free >= 2 * Self.margin ? free / 2 : Self.margin - scroll
        return CGRect(x: (start + CGFloat(index) * (card.width + Self.gap)).rounded(),
                      y: ((bounds.height - card.height - Self.header) / 2).rounded(), width: card.width, height: card.height)
    }

    /// The smallest move that shows the whole card.
    func scroll(showing index: Int, of count: Int, from scroll: CGFloat) -> CGFloat {
        let frame = frame(index, of: count, scroll: scroll)
        var result = scroll
        if frame.minX < Self.margin { result -= Self.margin - frame.minX }
        if frame.maxX > bounds.width - Self.margin { result += frame.maxX - (bounds.width - Self.margin) }
        return clamp(result, count)
    }

    func clamp(_ scroll: CGFloat, _ count: Int) -> CGFloat {
        let range = scrollRange(count)
        return min(max(scroll, range.lowerBound), range.upperBound)
    }

    /// The card under a point, its header included.
    func index(at point: CGPoint, of count: Int, scroll: CGFloat) -> Int? {
        (0..<count).first { index in
            var area = frame(index, of: count, scroll: scroll)
            area.size.height += Self.header
            return area.contains(point)
        }
    }
}
