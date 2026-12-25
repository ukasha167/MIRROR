import CoreGraphics

/// Where a card is: its frame and the radius of its corners, in points of the picture.
struct CardPlace: Equatable {
    var rect: CGRect
    var corner: CGFloat

    static func mix(_ a: CardPlace, _ b: CardPlace, _ share: CGFloat) -> CardPlace {
        CardPlace(rect: MirrorDesk.mix(a.rect, b.rect, share), corner: MirrorDesk.mix(a.corner, b.corner, share))
    }
}

/// A card on its way. The numbers are measured in the recordings of iPhone Mirroring (`PLAN.md` 7.4): an app that
/// opens has 52% of its width after 65 ms and 90% after 0.2 s, one that closes loses half of it in 0.1 s. The height
/// is a little later on the way up and earlier on the way down, so the card is nearly square around the icon.
struct CardMotion: Equatable {
    struct Speed {
        var width: CGFloat
        var height: CGFloat
        var damping: CGFloat = 1
        /// Parts of the way that it makes a second at the start.
        var push: CGFloat = 0

        static let open = Speed(width: 0.42, height: 0.5, push: 9)
        /// From a card in the App Switcher, which has the app's shape already.
        static let grow = Speed(width: 0.38, height: 0.38, push: 4)
        static let close = Speed(width: 0.35, height: 0.275)
        /// The hand let go.
        static let back = Speed(width: 0.36, height: 0.36, damping: 0.86)
    }

    var x: Spring, y: Spring, width: Spring, height: Spring, corner: Spring

    init(_ place: CardPlace) {
        x = Spring(place.rect.midX)
        y = Spring(place.rect.midY)
        width = Spring(place.rect.width)
        height = Spring(place.rect.height)
        corner = Spring(place.corner)
    }

    var place: CardPlace { Self.place(x.value, y.value, width.value, height.value, corner.value) }
    var target: CardPlace { Self.place(x.target, y.target, width.target, height.target, corner.target) }

    private static func place(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ corner: CGFloat) -> CardPlace {
        let (width, height) = (max(1, width), max(1, height))
        return CardPlace(rect: CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height), corner: max(0, corner))
    }

    /// `hand`: the speed that the hand gave it.
    mutating func aim(_ place: CardPlace, _ speed: Speed, hand: CGVector = .zero) {
        func aim(_ spring: inout Spring, _ target: CGFloat, _ response: CGFloat, _ extra: CGFloat = 0) {
            spring.aim(target, response: response, damping: speed.damping,
                       velocity: spring.velocity + (target - spring.value) * speed.push + extra)
        }
        aim(&x, place.rect.midX, speed.width, hand.dx)
        aim(&y, place.rect.midY, speed.width, hand.dy)
        aim(&width, place.rect.width, speed.width)
        aim(&height, place.rect.height, speed.height)
        aim(&corner, place.corner, speed.width)
    }

    mutating func step(_ time: CGFloat) {
        x.step(time)
        y.step(time)
        width.step(time)
        height.step(time)
        corner.step(time)
    }

    var rests: Bool { [x, y, width, height, corner].allSatisfy { $0.rests(within: 0.5) } }
}
