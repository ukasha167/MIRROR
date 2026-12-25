import AppKit
import MirrorRenderer

/// The arrow that comes out of the edge with the fingers. Full and round: letting go goes back.
final class BackArrowView: NSView {
    private let disc = CALayer()
    private let arrow = CAShapeLayer()
    private var isArmed = false
    private static let size: CGFloat = 40
    /// How far the middle of the disc comes out at most.
    private static let farthest: CGFloat = 34

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        disc.bounds = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        disc.cornerRadius = Self.size / 2
        disc.shadowOpacity = 0.25
        disc.shadowRadius = 5
        disc.shadowOffset = .zero
        disc.shadowPath = CGPath(ellipseIn: disc.bounds, transform: nil)
        disc.opacity = 0
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 23, y: 12))
        path.addLine(to: CGPoint(x: 15, y: 20))
        path.addLine(to: CGPoint(x: 23, y: 28))
        arrow.path = path
        arrow.fillColor = nil
        arrow.lineWidth = 2.5
        arrow.lineCap = .round
        arrow.lineJoin = .round
        disc.addSublayer(arrow)
        layer?.addSublayer(disc)
        colour()
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// `y` from the top. True when letting go has just begun to go back, or stopped to.
    @discardableResult func follow(fromLeft: Bool, distance: CGFloat, y: CGFloat) -> Bool {
        let part = min(1, distance / BackSwipe.needed)
        let out = part * Self.farthest - Self.size / 2 * (1 - part)
        still {
            disc.position = CGPoint(x: fromLeft ? out : bounds.width - out, y: bounds.height - min(max(y, Self.size), bounds.height - Self.size))
            disc.opacity = Float(min(1, part * 1.5))
            let size = 0.6 + 0.4 * part
            disc.transform = CATransform3DMakeScale(size, size, 1)
        }
        let isNow = distance >= BackSwipe.needed
        guard isNow != isArmed else { return false }
        isArmed = isNow
        colour()
        return true
    }

    func leave() {
        isArmed = false
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.18)
        disc.opacity = 0
        disc.transform = CATransform3DMakeScale(0.6, 0.6, 1)
        CATransaction.commit()
        colour()
    }

    var isShown: Bool { disc.opacity > 0 }

    private func colour() {
        disc.backgroundColor = isArmed ? CGColor(gray: 1, alpha: 0.96) : CGColor(gray: 0.25, alpha: 0.75)
        arrow.strokeColor = isArmed ? CGColor(gray: 0.1, alpha: 1) : CGColor(gray: 1, alpha: 0.95)
    }

    private func still(_ work: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        work()
        CATransaction.commit()
    }
}
