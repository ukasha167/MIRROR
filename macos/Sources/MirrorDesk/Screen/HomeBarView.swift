import AppKit

/// The bar at the bottom of the picture. A click goes Home. A drag upwards, or two fingers, take the app with them.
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
    var isOnLight = false { didSet { if isOnLight != oldValue { colour() } } }

    private let bar = CALayer()
    private var drag: (start: CGPoint, time: Double, model: HomeDrag)?
    private var restCheck: DispatchWorkItem?
    /// Android's own.
    private static let size = CGSize(width: 108, height: 4)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(bar)
        colour()
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Home")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func accessibilityPerformPress() -> Bool {
        onGesture(.ended(.home))
        return true
    }

    /// The bar and some room at its sides. The rest of the strip belongs to an app.
    private var grip: CGRect { isOnHome ? bounds : bounds.insetBy(dx: (bounds.width - Self.size.width * zoom) / 2 - 16 * zoom, dy: 0) }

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
        bar.frame = CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        bar.cornerRadius = size.height / 2
        CATransaction.commit()
    }

    private func colour() { bar.backgroundColor = CGColor(gray: isOnLight ? 0 : 1, alpha: 0.85) }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        drag = (event.locationInWindow, event.timestamp, HomeDrag())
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
