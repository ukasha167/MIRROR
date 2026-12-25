import AppKit
import QuartzCore

/// One app in the App Switcher: its card, and icon and name above it. The springs say where it is.
@MainActor
final class SwitcherCard {
    /// The app, also after its card left the model.
    let id: UInt32
    let package: String
    let card: AppCard
    /// Holds card and header, so that the cards cover each other's headers too.
    let layer = CALayer()
    private let icon = CALayer(), title = CATextLayer(), ring = CALayer()
    private static let iconSide: CGFloat = 24

    /// Its number in the row. It moves when a newer card goes.
    var slot: Spring
    /// How far the hand lifted it.
    var lift = Spring(0, response: 0.32, damping: 0.9)
    var alpha = Spring(1, response: 0.2)
    /// The user threw it away.
    var isLeaving = false

    init(_ info: SwitcherModel.Card, card: AppCard, slot: Int, scale: CGFloat) {
        (id, package, self.card) = (info.id, info.package, card)
        self.slot = Spring(CGFloat(slot), response: 0.38)
        for part in [layer, icon, title, ring] {
            part.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "opacity": NSNull(), "hidden": NSNull(), "zPosition": NSNull()]
        }
        icon.masksToBounds = true
        icon.minificationFilter = .trilinear
        title.string = info.name
        title.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        title.fontSize = 14
        title.truncationMode = .end
        title.contentsScale = scale
        title.foregroundColor = CGColor(gray: 1, alpha: 0.96)
        title.shadowOpacity = 0.45
        title.shadowRadius = 3
        title.shadowOffset = .zero
        ring.borderWidth = 3
        ring.borderColor = NSColor.controlAccentColor.cgColor
        ring.cornerCurve = .continuous
        ring.isHidden = true
        for part in [ring, card.layer, icon, title] { layer.addSublayer(part) }
        card.hasShadow = true
        showIcon()
    }

    func showIcon() {
        icon.contents = card.look.icon
        icon.cornerRadius = Self.iconSide * card.look.iconCorner
    }

    /// Only for somebody who uses the keyboard.
    var isSelected = false { didSet { ring.isHidden = !isSelected } }

    /// The card went to somebody else. Icon and name fade where they are, and then the rest is gone.
    func fadeHeader() {
        ring.isHidden = true
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue, fade.duration) = (layer.opacity, 0, 0.15)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [layer] in layer.removeFromSuperlayer() }
        layer.opacity = 0
        layer.add(fade, forKey: "leave")
        CATransaction.commit()
    }

    /// `nameShare`: how much of the name shows. `headerShare`: also of the icon, as the app comes from the window.
    func move(to place: CardPlace, nameShare: CGFloat, headerShare: CGFloat, dim: CGFloat) {
        card.move(to: place)
        card.dim = dim
        let rect = place.rect, side = Self.iconSide
        let bottom = rect.maxY + 8
        icon.frame = CGRect(x: rect.minX + 14, y: bottom, width: side, height: side)
        let start = icon.frame.maxX + 8
        title.frame = CGRect(x: start, y: bottom + (side - 18) / 2, width: max(0, rect.maxX - start), height: 18)
        icon.opacity = Float(headerShare)
        title.opacity = Float(headerShare * nameShare)
        ring.frame = rect.insetBy(dx: -5, dy: -5)
        ring.cornerRadius = place.corner + 5
        layer.opacity = Float(alpha.value)
    }
}
