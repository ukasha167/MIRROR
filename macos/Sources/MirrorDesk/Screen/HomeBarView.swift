import AppKit

/// The bar at the bottom of the picture. A click goes Home, a drag upwards takes the app with it.
final class HomeBarView: NSView {
    enum Gesture: Equatable {
        case moved(CGVector)
        case ended(HomeDrag.End)
        /// The hand rests up there.
        case rested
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
        guard var drag else { return }
        let offset = CGVector(dx: event.locationInWindow.x - drag.start.x, dy: event.locationInWindow.y - drag.start.y)
        drag.model.move(to: offset, at: event.timestamp - drag.time)
        self.drag = drag
        guard drag.model.isDrag else { return }
        onGesture(.moved(offset))
        // A hand that rests sends no more events.
        restCheck?.cancel()
        let due = event.timestamp - drag.time + HomeDrag.rest
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.drag?.model.rests(at: due) == true else { return }
            self.drag = nil
            onGesture(.rested)
        }
        restCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + HomeDrag.rest, execute: check)
    }

    override func mouseUp(with event: NSEvent) {
        restCheck?.cancel()
        guard let drag else { return }
        self.drag = nil
        onGesture(.ended(drag.model.end(at: event.timestamp - drag.time)))
    }

    override func scrollWheel(with event: NSEvent) { onScroll(event) }
}
