import AppKit

/// The bar at the bottom of the picture. A click goes Home, and a long press opens the App Switcher. A drag upwards, or two fingers, take the app with them.
final class HomeBarView: NSView {
    enum Gesture: Equatable {
        case moved(CGVector)
        /// The hand stands still up there. It may move on.
        case rested
        /// `speed`: of the hand, in points a second.
        case ended(HomeDrag.End, speed: CGVector = .zero)
    }

    var onGesture: (Gesture) -> Void = { _ in }
    /// Scrolling over the bar is for the app under it.
    var onScroll: (NSEvent) -> Void = { _ in }
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { place() } } }
    /// Home needs nothing from this strip, and a finger there would pull up the app list. So all of it is the bar.
    var isOnHome = false
    /// An iPhone shows no bar on its Home Screen. The strip still works there.
    var hidesBar = false {
        didSet {
            guard hidesBar != oldValue else { return }
            let fade = CABasicAnimation(keyPath: "opacity")
            (fade.fromValue, fade.toValue, fade.duration) = (bar.presentation()?.opacity ?? bar.opacity, hidesBar ? 0 : 1, 0.2)
            bar.opacity = hidesBar ? 0 : 1
            bar.add(fade, forKey: "hide")
        }
    }
    var isOnLight = false { didSet { if isOnLight != oldValue { colour() } } }

    private let bar = CALayer()
    private var drag: (start: CGPoint, time: Double, model: HomeDrag)?
    private var restCheck: DispatchWorkItem?
    private static let size = IPhoneShape.bar

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(bar)
        colour()
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(words("Home"))
        setAccessibilityCustomActions([NSAccessibilityCustomAction(name: words("App Switcher")) { [weak self] in
            MainActor.assumeIsolated { self?.onGesture(.ended(.recents)) }
            return true
        }])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func accessibilityPerformPress() -> Bool {
        onGesture(.ended(.home))
        return true
    }

    /// The bar and some room around it. The app under it draws to the edge, and the rest belongs to its buttons.
    private var grip: CGRect {
        guard !isOnHome else { return bounds }
        let width = (Self.size.width + 32) * zoom
        return CGRect(x: (bounds.width - width) / 2, y: 0, width: width, height: IPhoneShape.barGrip * zoom)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        !isHidden && alphaValue > 0 && grip.contains(convert(point, from: superview)) ? self : nil
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        place()
    }

    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let size = CGSize(width: Self.size.width * zoom, height: Self.size.height * zoom)
        bar.frame = CGRect(x: (bounds.width - size.width) / 2, y: IPhoneShape.barBottom * zoom, width: size.width, height: size.height)
        bar.cornerRadius = size.height / 2
        CATransaction.commit()
    }

    private func colour() { bar.backgroundColor = CGColor(gray: isOnLight ? 0 : 1, alpha: 0.85) }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        drag = (event.locationInWindow, event.timestamp, HomeDrag())
        // A hand that holds still sends no events.
        restCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in self?.pressedLong() }
        restCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + HomeDrag.press, execute: check)
    }

    /// The gesture is over here: what the hand does until it lets go counts no more.
    func pressedLong() {
        guard let drag, !drag.model.isDrag else { return }
        self.drag = nil
        onGesture(.rested)
        onGesture(.ended(.recents))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        move(to: CGVector(dx: event.locationInWindow.x - drag.start.x, dy: event.locationInWindow.y - drag.start.y), at: event.timestamp)
    }

    override func mouseUp(with event: NSEvent) { end(at: event.timestamp) }

    private func move(to offset: CGVector, at timestamp: Double) {
        guard var drag else { return }
        let time = timestamp - drag.time
        drag.model.move(to: offset, at: time)
        self.drag = drag
        guard drag.model.isDrag else { return }
        onGesture(.moved(offset))
        // A hand that rests sends no more events.
        restCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.drag?.model.rests(at: time + HomeDrag.rest) == true else { return }
            onGesture(.rested)
        }
        restCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + HomeDrag.rest, execute: check)
    }

    private func end(at timestamp: Double) {
        restCheck?.cancel()
        guard let drag else { return }
        self.drag = nil
        let time = timestamp - drag.time
        onGesture(.ended(drag.model.end(at: time), speed: drag.model.speed(at: time)))
    }

    // MARK: - Two fingers

    private enum Swipe { case undecided(CGVector), bar(CGVector), app }
    private var swipe: Swipe?

    /// Up belongs to the bar. Every other way is for the app under it.
    override func scrollWheel(with event: NSEvent) {
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let delta = CGVector(dx: event.scrollingDeltaX * sign, dy: -event.scrollingDeltaY * sign)
        if event.phase.contains(.began) { swipe = .undecided(.zero) }
        let isOver = !event.phase.isDisjoint(with: [.ended, .cancelled])
        switch swipe {
        case .undecided(let old):
            let moved = CGVector(dx: old.dx + delta.dx, dy: old.dy + delta.dy)
            swipe = .undecided(moved)
            guard max(abs(moved.dx), abs(moved.dy)) >= 3 else { break }
            if moved.dy > abs(moved.dx) {
                swipe = .bar(moved)
                drag = (.zero, event.timestamp, HomeDrag())
                move(to: moved, at: event.timestamp)
            } else {
                swipe = .app
                onScroll(event)
            }
        case .bar(let old):
            if delta != .zero, event.momentumPhase.isEmpty {
                let moved = CGVector(dx: old.dx + delta.dx, dy: old.dy + delta.dy)
                swipe = .bar(moved)
                move(to: moved, at: event.timestamp)
            }
            if isOver { end(at: event.timestamp) }
        case .app, nil:
            onScroll(event)
        }
        // What the trackpad sends after a swipe of the bar is for nobody.
        if isOver, case .undecided = swipe { swipe = nil }
        if event.momentumPhase.contains(.ended) { swipe = nil }
    }
}
