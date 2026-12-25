import CoreGraphics

/// Where the cards of the App Switcher are, in a view whose origin is at the bottom left. The newest app is on the
/// right, older ones lie to its left.
///
/// A place is a number of cards: 0 is the card in front, 1 the next older one, -1 the next newer one. In a window in
/// the phone's shape the older cards lie under each other, as on an iPhone. The shares of the width and the height are
/// measured in the recording of iPhone Mirroring (`PLAN.md` 7.4). In a wide window they stand side by side.
struct SwitcherLayout: Equatable {
    /// Of the window's width and height.
    static let share: CGFloat = 0.67
    private static let wideShare: CGFloat = 0.46
    private static let wideGap: CGFloat = 36
    /// The left edge of the card in front, and where the oldest ones end up.
    private static let front: CGFloat = 0.18, end: CGFloat = -0.02
    /// Each older card keeps this part of the way to the end.
    private static let pile: CGFloat = 0.4
    /// How far a newer card gives way to the right.
    private static let away: CGFloat = 0.62
    /// The free space under the card.
    private static let below: CGFloat = 0.178
    /// Icon and name above the card.
    static let header: CGFloat = 38

    let bounds: CGSize
    let isDeck: Bool

    init(bounds: CGSize) {
        self.bounds = bounds
        isDeck = bounds.width < bounds.height * 1.1
    }

    private var size: CGSize {
        let share = isDeck ? Self.share : Self.wideShare
        return CGSize(width: bounds.width * share, height: bounds.height * share)
    }

    func rect(_ place: CGFloat) -> CGRect {
        guard isDeck else {
            let x = (bounds.width - size.width) / 2 - place * (size.width + Self.wideGap)
            return CGRect(origin: CGPoint(x: x, y: (bounds.height - size.height - Self.header) / 2), size: size)
        }
        let scale = place > 0 ? max(0.9, 1 - 0.03 * place) : 1
        let card = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: left(place) * bounds.width, y: Self.below * bounds.height + (size.height - card.height) / 2,
                      width: card.width, height: card.height)
    }

    /// The left edge as a part of the width. Both halves meet with the same slope, so a card never jerks.
    private func left(_ place: CGFloat) -> CGFloat {
        let reach = Self.front - Self.end
        guard place < 0 else { return Self.end + reach * pow(Self.pile, place) }
        let slope = -reach * log(Self.pile)
        return Self.front - slope * place + (Self.away - slope) * place * place
    }

    /// Points of a swipe that bring the next card to the front. The card stays under the fingers.
    var step: CGFloat { isDeck ? bounds.width * Self.away : size.width + Self.wideGap }

    /// Older cards are darker.
    func dim(_ place: CGFloat) -> CGFloat { isDeck ? min(0.35, max(0, place) * 0.12) : 0 }

    /// Only the card in front and newer ones show their names. The next card would cover the others.
    func nameShare(_ place: CGFloat) -> CGFloat { isDeck ? 1 - ramp(place, from: 0.15, to: 0.6) : 1 }

    /// The icons of the oldest cards would lie on each other at the edge.
    func iconShare(_ place: CGFloat) -> CGFloat { isDeck ? 1 - ramp(place, from: 1.1, to: 1.9) : 1 }

    /// Beyond this the cards lie exactly under each other.
    func isSeen(_ place: CGFloat) -> Bool {
        let rect = rect(place)
        return (!isDeck || place < 5) && rect.minX < bounds.width && rect.maxX > 0
    }

    /// The front of the row, for a hand that let go at `front` with `speed` cards a second.
    static func landing(from front: CGFloat, speed: CGFloat, count: Int) -> CGFloat {
        min(max((front + speed * 0.22).rounded(), 0), CGFloat(max(0, count - 1)))
    }

    /// The row gives way a little beyond its ends.
    static func resist(_ front: CGFloat, count: Int) -> CGFloat {
        let last = CGFloat(max(0, count - 1))
        if front < 0 { return front * 0.3 }
        return front > last ? last + (front - last) * 0.3 : front
    }
}
