import AppKit
import MirrorRenderer
import SwiftUI

/// Quick Settings over the phone's picture. One spring moves all of it, as in the app list of Home: the pieces come down
/// with the hand, the screen behind them gets dark and blurred, and all goes on from the speed of the hand.
final class QuickSettingsHostView: NSView {
    let model = QuickSettingsModel()
    /// How much of it is there.
    var onShare: (CGFloat) -> Void = { _ in }
    private var host: NSHostingView<QuickSettingsView>?
    /// How much of it is there now.
    private(set) var motion = Spring(0, response: 0.4)
    private(set) lazy var clock = MotionClock(self)
    var reducesMotion: () -> Bool = { MotionSettings.reducesMotion }
    private let shade = CALayer()
    /// Holds the pieces and moves them. AppKit sets the transform of a view's own layer back, but not this one.
    private let mover = NSView()
    private static let darkest: CGFloat = 0.58
    /// Shares a second that a hand can give, however hard it flicks.
    private static let topSpeed: CGFloat = 3
    /// The pieces stay under the hand over this way.
    private var reach: CGFloat { max(1, bounds.height * HomeView.listReach) }
    /// The window puts it over the phone's picture.
    let blur = QuickBlur()
    var topInset: CGFloat = 34 {
        didSet {
            guard abs(topInset - oldValue) > 0.5 else { return }
            host?.rootView = content
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        isHidden = true
        shade.backgroundColor = .black
        shade.actions = ["bounds": NSNull(), "position": NSNull(), "opacity": NSNull()]
        layer?.addSublayer(shade)
        mover.wantsLayer = true
        mover.autoresizingMask = [.width, .height]
        mover.frame = bounds
        addSubview(mover)
        clock.onStep = { [weak self] in self?.step($0) ?? false }
        let hosting = NSHostingView(rootView: content)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        mover.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: mover.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: mover.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: mover.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: mover.bottomAnchor),
        ])
        host = hosting
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var content: QuickSettingsView {
        QuickSettingsView(model: model, topInset: topInset) { [weak self] in self?.push($0) }
    }

    // MARK: - The hand

    /// The two fingers that push it up: how far, and how fast.
    private var fingers: (distance: CGFloat, speed: HandSpeed)?

    /// SwiftUI looks for what scrolls, finds nothing here, and would let the event through to the app.
    /// While a hand still pulls it down, all events stay with the view where that swipe began: macOS looks for the
    /// view again for each of them, and without the last one the sheet would stay halfway.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard model.isOpen, !isHidden, frame.contains(point) else { return nil }
        switch NSApp?.currentEvent?.type {
        case .scrollWheel, .magnify, .rotate, .rightMouseDown, .otherMouseDown: return self
        default: return super.hitTest(point) ?? self
        }
    }

    /// Nothing of this is for the app under it.
    override func scrollWheel(with event: NSEvent) {
        guard model.isOpen else { return }
        if event.phase.isEmpty, event.momentumPhase.isEmpty {
            if event.hand.dy > 0 { model.close() }
            return
        }
        if event.phase.contains(.began) { fingers = (0, HandSpeed()) }
        guard event.momentumPhase.isEmpty, var now = fingers else { return }
        now.distance += event.hand.dy
        now.speed.moved(to: CGVector(dx: 0, dy: now.distance), at: event.timestamp)
        fingers = now
        guard !event.phase.isDisjoint(with: [.ended, .cancelled]) else { return push(.moved(now.distance)) }
        fingers = nil
        push(event.phase.contains(.ended) ? .ended(now.distance, speed: now.speed.at(event.timestamp).dy) : .ended(goes: false))
    }

    override func magnify(with event: NSEvent) {}
    override func rotate(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}

    /// Where it was when the hand came. It may still have been on its way.
    private var grabbed: CGFloat?
    /// With Reduce Motion the pieces move only with a hand, as the app list does. Without one they fade.
    private var isByHand = false
    /// Of the hand that just let go, in shares a second.
    private var handSpeed: CGFloat = 0

    /// Down from the top of the screen.
    func pull(_ pull: QuickPull) {
        guard !model.isOpen else { return }
        switch pull {
        case .moved(let distance): follow(distance)
        case .ended(let goes, let speed):
            letGo(speed)
            if goes {
                model.open()
            } else {
                model.share = 0
                setShown(false)
            }
        }
    }

    /// Takes it away, also when a hand holds it halfway.
    func close() {
        if model.isOpen { model.close() } else if !isHidden { pull(.ended(goes: false)) }
    }

    /// Up again.
    func push(_ push: QuickPull) {
        guard model.isOpen else { return }
        switch push {
        case .moved(let distance): follow(-distance)
        case .ended(let goes, let speed):
            letGo(-speed)
            if goes {
                model.close()
            } else {
                model.share = 1
                setShown(true)
            }
        }
    }

    /// `distance`: down, in points.
    private func follow(_ distance: CGFloat) {
        let start = grabbed ?? motion.value
        grabbed = start
        isByHand = true
        motion.set(min(max(start + distance / reach, 0), 1))
        model.share = motion.value
        isHidden = false
        place()
    }

    private func letGo(_ speed: CGFloat) {
        grabbed = nil
        handSpeed = speed / reach
    }

    // MARK: - The movement

    /// How far the pieces are above their place.
    var lift: CGFloat { mover.layer?.sublayerTransform.m42 ?? 0 }

    private func step(_ time: CGFloat) -> Bool {
        motion.step(time)
        let rests = motion.settle(within: 0.002)
        place()
        if rests { isByHand = false }
        if rests, motion.value == 0 { isHidden = true }
        return !rests
    }

    /// Puts everything where the spring says.
    private func place() {
        let share = min(max(motion.value, 0), 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = bounds
        shade.opacity = Float(share * Self.darkest)
        mover.layer?.sublayerTransform = CATransform3DMakeTranslation(0, reducesMotion() && !isByHand ? 0 : (1 - share) * reach, 0)
        mover.layer?.opacity = Float(ramp(share, from: 0.1, to: 0.8))
        CATransaction.commit()
        blur.show(share)
        onShare(share)
    }

    override func layout() {
        super.layout()
        if !isHidden { place() }
    }

    override var acceptsFirstResponder: Bool { !isHidden }

    override func cancelOperation(_ sender: Any?) { model.close() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { model.close() } else { super.keyDown(with: event) }
    }

    func setShown(_ shown: Bool, animated: Bool = true) {
        let speed = handSpeed
        (grabbed, handSpeed) = (nil, 0)
        if shown { isHidden = false } else if isHidden { return }
        motion.aim(shown ? 1 : 0, response: reducesMotion() ? 0.15 : shown ? 0.4 : 0.36)
        // On from the speed of the hand, but never beyond the end.
        let most = min(Self.topSpeed, 0.9 * 2 * .pi / motion.response * abs(motion.target - motion.value))
        if speed != 0 { motion.velocity = min(max(speed, -most), most) }
        if !animated { motion.set(motion.target) }
        clock.run()
    }
}

/// Crisp geometric Bluetooth mark that renders at any scale without missing SF Symbols.
struct BluetoothMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let midX = rect.midX
        let left = rect.minX + rect.width * 0.1
        let right = rect.maxX - rect.width * 0.05
        let upper = rect.minY + rect.height * 0.27
        let lower = rect.minY + rect.height * 0.73
        path.move(to: CGPoint(x: left, y: upper))
        path.addLine(to: CGPoint(x: right, y: lower))
        path.addLine(to: CGPoint(x: midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: midX, y: rect.minY))
        path.addLine(to: CGPoint(x: right, y: upper))
        path.addLine(to: CGPoint(x: left, y: lower))
        return path
    }
}
