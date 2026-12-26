import AppKit
import CoreVideo
import QuartzCore

/// The swipe back as an iPhone shows it: the screen follows the fingers, and the one before it comes out from under
/// it. Both are still pictures. The phone goes back under them, and then they give way to its live picture.
final class BackPreviewView: NSView {
    enum State: Equatable {
        case empty
        case held
        /// The fingers are up.
        case leaving, returning
        /// The previous screen covers the phone until it is there itself.
        case covering
    }

    private(set) var state = State.empty
    private(set) lazy var clock = MotionClock(self)
    private let behind = CALayer(), shade = CALayer(), front = CALayer()
    /// The decoder must not use them again while they are on screen.
    private var pictures: [CVPixelBuffer] = []
    private var way = Spring(0, response: 0.35)
    private var speed = HandSpeed()
    private var fromLeft = true
    /// `uncover` came while the front screen still moved.
    private var isUncovered = false

    /// How far the previous screen lies to the side at first, as a part of the width.
    private static let parallax: CGFloat = 0.3
    private static let darkest: Float = 0.12
    private static let fade = 0.15

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        shade.backgroundColor = .black
        front.shadowOpacity = 0.25
        front.shadowRadius = 12
        front.shadowOffset = .zero
        for each in [behind, shade, front] { layer?.addSublayer(each) }
        isHidden = true
        setAccessibilityElement(false)
        clock.onStep = { [weak self] in self?.step($0) ?? false }
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        let isOther = newSize != frame.size
        super.setFrameSize(newSize)
        if isOther { clear() }
    }

    /// False when a picture cannot be shown.
    func begin(now: CVPixelBuffer, before: CVPixelBuffer, fromLeft: Bool) -> Bool {
        guard let top = CVPixelBufferGetIOSurface(now)?.takeUnretainedValue(),
              let under = CVPixelBufferGetIOSurface(before)?.takeUnretainedValue() else { return false }
        clear()
        (pictures, self.fromLeft, state) = ([now, before], fromLeft, .held)
        still {
            (front.contents, behind.contents) = (top, under)
            front.isHidden = false
            layer?.removeAllAnimations()
            for each in [behind, shade, front] { each.frame = bounds }
            front.shadowPath = CGPath(rect: bounds, transform: nil)
            place()
        }
        isHidden = false
        return true
    }

    /// `distance` in points, from the edge.
    func follow(_ distance: CGFloat, at time: Double) {
        guard state == .held else { return }
        speed.moved(to: CGVector(dx: distance, dy: 0), at: time)
        way.set(distance.clamped(to: 0...bounds.width))
        still { place() }
    }

    func end(goesBack: Bool, at time: Double) {
        guard state == .held else { return }
        state = goesBack ? .leaving : .returning
        way.aim(goesBack ? bounds.width : 0, velocity: speed.at(time).dx)
        clock.run()
    }

    /// The phone has gone back, or cannot.
    func uncover() {
        switch state {
        case .covering: fadeOut()
        case .leaving: isUncovered = true
        case .empty, .held, .returning: break
        }
    }

    func clear() {
        clock.stop()
        (state, pictures, isUncovered) = (.empty, [], false)
        speed = HandSpeed()
        way.set(0)
        isHidden = true
        still { (front.contents, behind.contents) = (nil, nil) }
    }

    private func step(_ time: CGFloat) -> Bool {
        way.step(time)
        let rests = way.settle(within: 0.5)
        place()
        guard rests else { return true }
        if state == .leaving {
            state = .covering
            front.isHidden = true
            if isUncovered { fadeOut() }
        } else {
            clear()
        }
        return false
    }

    private func place() {
        let width = max(1, bounds.width), part = (way.value / width).clamped(to: 0...1), side: CGFloat = fromLeft ? 1 : -1
        front.position.x = bounds.midX + way.value.clamped(to: 0...width) * side
        behind.position.x = bounds.midX - width * Self.parallax * (1 - part) * side
        shade.opacity = Self.darkest * Float(1 - part)
    }

    private func fadeOut() {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = Self.fade
        superview?.layer?.add(fade, forKey: "uncover")
        clear()
    }

    private func still(_ work: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        work()
        CATransaction.commit()
    }
}
