import AppKit
import MirrorRenderer
import QuartzCore

/// Draws Android's back arrow at the edge of the picture, in the colours of the phone's theme.
/// `BackArrowMotion` says how it moves.
final class BackArrowView: NSView {
    struct Colours: Equatable {
        var arrow = CGColor(gray: 0.89, alpha: 1)
        var disc = CGColor(gray: 0.28, alpha: 1)
    }

    var colours = Colours() { didSet { if colours != oldValue { colour() } } }
    /// Points for each dp.
    var zoom: CGFloat = 1
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private let disc = CAShapeLayer(), arrow = CAShapeLayer()
    private(set) var motion = BackArrowMotion()
    private var fromLeft = true
    private var startY: CGFloat?
    private var goesBack = false
    private var link: CADisplayLink?
    private var lastFrame = 0.0
    /// After a pause the arrow goes on where it was, and does not jump.
    private static let longestStep = 1.0 / 30

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        arrow.fillColor = nil
        arrow.lineCap = .square
        arrow.lineJoin = .miter
        disc.opacity = 0
        disc.addSublayer(arrow)
        layer?.addSublayer(disc)
        colour()
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// `y` from the top. True when letting go has just begun to go back, or stopped to.
    @discardableResult func follow(fromLeft: Bool, distance: CGFloat, y: CGFloat, goesBack: Bool) -> Bool {
        let start = startY ?? y
        (self.fromLeft, startY) = (fromLeft, start)
        motion.follow(distance: distance / zoom, up: (start - y) / zoom, goesBack: goesBack, display: bounds.width / zoom)
        defer { self.goesBack = goesBack }
        run()
        return goesBack != self.goesBack
    }

    func leave(goesBack: Bool) {
        motion.end(goesBack: goesBack)
        self.goesBack = false
        run()
    }

    var isShown: Bool { motion.phase != .gone && motion.phase != .cancelled && motion.phase != .committed }

    private func colour() {
        disc.fillColor = colours.disc
        arrow.strokeColor = colours.arrow
    }

    // MARK: - Frames

    private func run() {
        guard !reducesMotion(), window != nil else {
            // Everything is at its end at once.
            motion.step(10)
            return draw()
        }
        guard link == nil else { return }
        lastFrame = CACurrentMediaTime()
        let link = displayLink(target: self, selector: #selector(frameCame))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func frameCame(_ link: CADisplayLink) {
        let time = min(Self.longestStep, max(0, link.targetTimestamp - lastFrame))
        lastFrame = link.targetTimestamp
        let moves = motion.step(time)
        draw()
        if !moves { stop() }
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() }
    }

    private func draw() {
        if motion.phase == .gone { startY = nil }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard motion.phase != .gone else { return disc.opacity = 0 }
        let size = CGSize(width: max(0, motion.width.value), height: max(0, motion.height.value))
        disc.opacity = Float(motion.alpha.value.clamped(to: 0...1))
        disc.path = Self.drop(size, edge: motion.edgeCorner.value, far: motion.farCorner.value)
        let (length, rise) = (motion.arrowLength.value, motion.arrowHeight.value)
        // It points to the left on both sides, and the right side is drawn mirrored.
        let tip = (size.width - length) / 2
        let (point, back) = fromLeft ? (tip, tip + length) : (tip + length, tip)
        let line = CGMutablePath()
        line.addLines(between: [CGPoint(x: back, y: -rise), CGPoint(x: point, y: 0), CGPoint(x: back, y: rise)])
        arrow.path = line
        arrow.lineWidth = BackArrowMotion.lineWidth
        arrow.opacity = Float(motion.arrowAlpha.value.clamped(to: 0...1))
        let half = motion.height.resting / 2 * zoom
        let y = (bounds.height - (startY ?? 0)).clamped(to: half...max(half, bounds.height - half)) + motion.y.value * zoom
        let (scale, pivot) = (motion.scale.value, motion.pivot.value)
        var place = CATransform3DMakeTranslation(fromLeft ? 0 : bounds.width, y, 0)
        place = CATransform3DScale(place, fromLeft ? zoom : -zoom, zoom, 1)
        place = CATransform3DTranslate(place, motion.x.value + pivot, 0, 0)
        place = CATransform3DScale(place, scale, scale, 1)
        disc.transform = CATransform3DTranslate(place, -pivot, 0, 0)
    }

    /// A rectangle from x 0, around y 0, with other corners at the edge than away from it.
    private static func drop(_ size: CGSize, edge: CGFloat, far: CGFloat) -> CGPath {
        let most = max(0, min(size.width, size.height) / 2)
        let (edge, far) = (edge.clamped(to: 0...most), far.clamped(to: 0...most))
        let (right, top, bottom) = (size.width, size.height / 2, -size.height / 2)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addArc(tangent1End: CGPoint(x: 0, y: top), tangent2End: CGPoint(x: right, y: top), radius: edge)
        path.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right, y: bottom), radius: far)
        path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: 0, y: bottom), radius: far)
        path.addArc(tangent1End: CGPoint(x: 0, y: bottom), tangent2End: CGPoint(x: 0, y: top), radius: edge)
        path.closeSubpath()
        return path
    }
}
