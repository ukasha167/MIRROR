import AppKit
import QuartzCore

/// One card: icon, name and close button, and the app's picture below them. Layers only, so that the
/// window server moves them at the rate of the screen while the main thread does something else.
@MainActor
final class SwitcherCardLayer {
    static let closeSide: CGFloat = 22
    private static let corner: CGFloat = 12
    private static let iconSide: CGFloat = 22

    let layer = CALayer()
    /// The app, also after its card left the model.
    let id: UInt32
    private let ring = CALayer()
    private let shadow = CALayer()
    private let picture = CALayer()
    private let emptyIcon = CALayer()
    private let icon = CALayer()
    private let title = CATextLayer()
    private let close = CAShapeLayer()
    private let cross = CAShapeLayer()
    private let size: CGSize

    /// `size` is the picture's. The header comes on top.
    init(_ card: SwitcherModel.Card, size: CGSize, scale: CGFloat) {
        id = card.id
        self.size = size
        layer.bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height + SwitcherLayout.header)
        let place = CGRect(origin: .zero, size: size)

        shadow.frame = place
        shadow.shadowPath = CGPath(roundedRect: place, cornerWidth: Self.corner, cornerHeight: Self.corner, transform: nil)
        shadow.shadowRadius = 14
        shadow.shadowOffset = CGSize(width: 0, height: -5)
        shadow.shadowOpacity = 0.3
        ring.frame = place.insetBy(dx: -6, dy: -6)
        ring.cornerRadius = Self.corner + 6
        ring.cornerCurve = .continuous
        ring.borderWidth = 3
        picture.frame = place
        picture.cornerRadius = Self.corner
        picture.cornerCurve = .continuous
        picture.masksToBounds = true
        picture.contentsGravity = .resizeAspectFill
        picture.minificationFilter = .trilinear
        let side = min(72, min(size.width, size.height) * 0.4)
        emptyIcon.frame = CGRect(x: place.midX - side / 2, y: place.midY - side / 2, width: side, height: side)
        emptyIcon.contentsGravity = .resizeAspect

        let row = size.height + (SwitcherLayout.header - Self.iconSide) / 2
        icon.frame = CGRect(x: 2, y: row, width: Self.iconSide, height: Self.iconSide)
        icon.contentsGravity = .resizeAspect
        for (part, side) in [(icon, Self.iconSide), (emptyIcon, side)] {
            // Android leaves the corners to whoever shows the icon.
            part.cornerRadius = side * 0.225
            part.cornerCurve = .continuous
            part.masksToBounds = true
        }
        title.string = card.name
        title.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        title.fontSize = 13
        title.truncationMode = .end
        title.contentsScale = scale

        close.frame = closeFrame
        close.path = CGPath(ellipseIn: CGRect(origin: .zero, size: closeFrame.size), transform: nil)
        let arms = CGMutablePath()
        for (from, to) in [(CGPoint(x: 7, y: 7), CGPoint(x: 15, y: 15)), (CGPoint(x: 7, y: 15), CGPoint(x: 15, y: 7))] {
            arms.move(to: from)
            arms.addLine(to: to)
        }
        cross.path = arms
        cross.lineWidth = 1.8
        cross.lineCap = .round
        close.addSublayer(cross)
        for part in [shadow, ring, picture, icon, title, close] { layer.addSublayer(part) }
        picture.addSublayer(emptyIcon)
        update(card)
        show(selected: false, hovered: false)
    }

    /// In the card's own coordinates.
    var closeFrame: CGRect {
        CGRect(x: size.width - Self.closeSide - 1, y: size.height + (SwitcherLayout.header - Self.closeSide) / 2,
               width: Self.closeSide, height: Self.closeSide)
    }

    func update(_ card: SwitcherModel.Card) {
        icon.contents = card.icon
        // The name starts at the edge while there is no icon.
        let start: CGFloat = card.icon == nil ? 2 : Self.iconSide + 9
        title.frame = CGRect(x: start, y: size.height + (SwitcherLayout.header - 17) / 2, width: max(0, closeFrame.minX - 8 - start), height: 17)
        picture.contents = card.image
        emptyIcon.contents = card.isWaiting || card.image != nil ? nil : card.icon
    }

    func show(selected: Bool, hovered: Bool) {
        ring.isHidden = !selected
        close.isHidden = !selected && !hovered
    }

    /// Call it with the view's appearance as the current one.
    func updateColors() {
        ring.borderColor = NSColor.controlAccentColor.cgColor
        shadow.shadowColor = NSColor.black.cgColor
        picture.backgroundColor = NSColor.controlBackgroundColor.cgColor
        title.foregroundColor = NSColor.labelColor.cgColor
        close.fillColor = NSColor.tertiaryLabelColor.cgColor
        cross.strokeColor = NSColor.labelColor.cgColor
    }
}
