import AppKit
import QuartzCore

/// The phone while it turns a quarter: one stiff body, as a phone in the hand. What it showed before lies on its side
/// at the end, and what it shows next stands upright then. The real window is out of sight meanwhile, because a window
/// cannot turn.
final class TurnPanel: NSWindow {
    /// The picture's place on the screen and its corners.
    struct Side {
        let picture: CGRect
        let corner: CGFloat
    }

    static let time = 0.25
    private static let margin: CGFloat = 48

    /// Gets the phone's pictures while the panel shows.
    let next = CALayer()
    private let old = CALayer()
    private let body = CALayer(), clip = CALayer()

    /// `oldPlace`: where in the picture the app was, when a hand had moved it.
    init(from start: Side, showing contents: Any?, at oldPlace: CGRect? = nil) {
        super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isExcludedFromWindowsMenu = true
        collectionBehavior = [.ignoresCycle, .fullScreenNone]
        setAccessibilityElement(false)
        let whole = CGRect(origin: .zero, size: start.picture.size)
        body.bounds = whole
        clip.frame = whole
        clip.cornerRadius = start.corner
        clip.cornerCurve = .continuous
        clip.masksToBounds = true
        clip.backgroundColor = .black
        old.frame = oldPlace ?? whole
        old.contents = contents
        old.contentsGravity = .resize
        body.shadowOpacity = 0.32
        body.shadowRadius = 16
        body.shadowOffset = CGSize(width: 0, height: -6)
        body.shadowPath = CGPath(roundedRect: whole, cornerWidth: min(start.corner, whole.width / 2), cornerHeight: min(start.corner, whole.height / 2), transform: nil)
        for part in [old, next] { clip.addSublayer(part) }
        body.addSublayer(clip)
        let view = NSView()
        view.wantsLayer = true
        view.layer?.addSublayer(body)
        contentView = view
        self.start = start
    }

    private var start = Side(picture: .zero, corner: 0)

    /// Turns to `end`: a portrait phone to the left, as most people hold a game, and a landscape one back again.
    func turn(to end: Side, then done: @escaping @MainActor () -> Void) {
        let angle: CGFloat = end.picture.size.isWide ? .pi / 2 : -.pi / 2
        // Room for the diagonal on the whole way.
        let side = hypot(max(start.picture.width, end.picture.width), max(start.picture.height, end.picture.height)) + 2 * Self.margin
        let middle = CGPoint(x: (start.picture.midX + end.picture.midX) / 2, y: (start.picture.midY + end.picture.midY) / 2)
        let reach = side + 2 * max(abs(start.picture.midX - end.picture.midX), abs(start.picture.midY - end.picture.midY))
        setFrame(CGRect(x: middle.x - reach / 2, y: middle.y - reach / 2, width: reach, height: reach), display: false)
        func place(_ picture: CGRect) -> CGPoint { CGPoint(x: picture.midX - frame.minX, y: picture.midY - frame.minY) }
        let scale = end.picture.width / max(start.picture.height, 1)
        let last = CATransform3DScale(CATransform3DMakeRotation(angle, 0, 0, 1), scale, scale, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        next.bounds = CGRect(origin: .zero, size: start.picture.size.turned)
        next.position = CGPoint(x: body.bounds.midX, y: body.bounds.midY)
        next.transform = CATransform3DMakeRotation(-angle, 0, 0, 1)
        next.contentsGravity = .resize
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done() } }
        CATransaction.setAnimationDuration(Self.time)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        animate(body, "position", from: place(start.picture), to: place(end.picture))
        animate(body, "transform", from: CATransform3DIdentity, to: last)
        body.position = place(end.picture)
        body.transform = last
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue, fade.duration) = (0, 1, Self.time * 0.6)
        next.add(fade, forKey: "come")
        CATransaction.commit()
    }

    private func animate(_ layer: CALayer, _ key: String, from: Any, to: Any) {
        let animation = CABasicAnimation(keyPath: key)
        (animation.fromValue, animation.toValue) = (from, to)
        layer.add(animation, forKey: key)
    }
}
