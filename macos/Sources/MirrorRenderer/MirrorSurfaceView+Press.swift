import AppKit

/// Right-click and force click, which are a long press on the phone, and the pointer that hovers.
///
/// Few Android apps know a right mouse button, but all of them know a long press. The finger goes down, presses hard
/// as soon as Android can tell it from a tap, and stays down for the time of a long press even when the button is
/// up sooner. So an app that does not know hard presses opens its menu too, only later.
extension MirrorSurfaceView {
    struct LongPress {
        enum Button { case left, right }

        let button: Button
        /// In the window.
        let location: CGPoint
        /// When the finger went down, in seconds since the Mac started.
        let start: TimeInterval
        var isReleased = false
        /// The app has seen a long press by now, so the finger may move and go up.
        var isLong = false
        var steps: [DispatchWorkItem] = []
    }

    /// A finger from a click, before a force click makes a long press of it.
    struct Press {
        let location: CGPoint
        let start: TimeInterval
    }

    /// Android waits 0.1 s before it takes a finger in a list for a press, and drops a hard press before that.
    public static let hardPressDelay = 0.13
    /// Android's long press takes 0.4 s and that of Flutter apps 0.5 s. The rest is for a slow connection.
    static let longPressTime = 0.6
    /// A finger that moved this far, in points, drags.
    private static let slop: CGFloat = 4

    // MARK: - Right-click

    public override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        // A click that is still down, or the end of the last right-click.
        guard longPress == nil, pressed == nil, heldClick == nil else { return }
        endMark()
        beginLongPress(.right, event)
    }

    public override func rightMouseDragged(with event: NSEvent) { _ = onDragOut(event) || longPressDragged(.right, event) }

    public override func rightMouseUp(with event: NSEvent) { _ = onDragOutUp() || longPressUp(.right, event) }

    /// The left button takes this way with Control, as everywhere on the Mac.
    func beginLongPress(_ button: LongPress.Button, _ event: NSEvent) {
        onInput()
        leaveHover()
        scroll(.cancelled, at: event.locationInWindow, by: .zero, time: event.timestamp)
        touch(.down, at: event.locationInWindow)
        startLongPress(LongPress(button: button, location: event.locationInWindow, start: Self.now))
    }

    // MARK: - Force click

    public override func pressureChange(with event: NSEvent) {
        if event.stage == 2 { forceClick() }
    }

    /// The trackpad clicks a second time by itself.
    package func forceClick() {
        guard longPress == nil, let press = pressed ?? heldPress else { return }
        passClick()
        pressed = nil
        startLongPress(LongPress(button: .left, location: press.location, start: press.start))
    }

    /// The click still waits at the edge.
    private var heldPress: Press? {
        heldClick.flatMap { $0.swipe.isBack ? nil : Press(location: $0.down.locationInWindow, start: Self.now) }
    }

    /// Remembers a click, for a force click that may follow.
    func notePress(_ event: NSEvent) { pressed = Press(location: event.locationInWindow, start: Self.now) }

    /// A finger that drags does not press hard any more.
    func noteDrag(_ event: NSEvent) {
        guard let press = pressed else { return }
        if hypot(event.locationInWindow.x - press.location.x, event.locationInWindow.y - press.location.y) > Self.slop { pressed = nil }
    }

    // MARK: - The long press

    private func startLongPress(_ press: LongPress) {
        var press = press
        let hard = DispatchWorkItem { [weak self] in self?.touch(.move, at: press.location, isHard: true) }
        let long = DispatchWorkItem { [weak self] in self?.pressIsLong() }
        press.steps = [hard, long]
        longPress = press
        let passed = Self.now - press.start
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, Self.hardPressDelay - passed), execute: hard)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, Self.longPressTime - passed), execute: long)
    }

    var isLongPress: Bool { longPress?.isLong == true }

    private func pressIsLong() {
        guard let press = longPress else { return }
        longPress?.isLong = true
        if press.isReleased { endLongPress(at: press.location) }
    }

    private func endLongPress(at location: CGPoint) {
        longPress = nil
        touch(.up, at: location)
    }

    /// True: the movement belongs to the long press. Until the app knows it as one, a movement would make a drag of it.
    func longPressDragged(_ button: LongPress.Button, _ event: NSEvent) -> Bool {
        guard let press = longPress, press.button == button, !press.isReleased else { return false }
        if press.isLong { touch(.move, at: event.locationInWindow) }
        return true
    }

    /// True: the button belongs to the long press.
    func longPressUp(_ button: LongPress.Button, _ event: NSEvent) -> Bool {
        guard let press = longPress, press.button == button, !press.isReleased else { return false }
        longPress?.isReleased = true
        if press.isLong { endLongPress(at: event.locationInWindow) }
        return true
    }

    /// Another gesture begins. A finger that went up now might be a tap.
    func cancelLongPress() {
        guard let press = longPress else { return }
        press.steps.forEach { $0.cancel() }
        longPress = nil
        touch(.cancel, at: press.location)
    }

    private func touch(_ action: ScrcpyControlEncoder.TouchAction, at location: CGPoint, isHard: Bool = false) {
        guard let (x, y, w, h) = mappedPosition(location) else { return }
        onControl?(ScrcpyControlEncoder.injectTouch(
            action: action, pointerId: ScrcpyControlEncoder.fingerPointerId, x: x, y: y, screenWidth: w, screenHeight: h,
            pressure: action == .down || action == .move ? 1 : 0, actionButton: 0,
            buttons: isHard ? ScrcpyControlEncoder.hardPressMask : 0))
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: - Hover

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard trackingAreas.isEmpty else { return }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    public override func mouseMoved(with event: NSEvent) {
        // The bars, the toolbar and Home lie over the picture, and tracking areas do not know that.
        guard let content = window?.contentView, let parent = content.superview,
              content.hitTest(parent.convert(event.locationInWindow, from: nil)) === self else { return leaveHover() }
        hover(at: event.locationInWindow)
    }

    public override func mouseExited(with event: NSEvent) { leaveHover() }

    /// `location` in the window.
    package func hover(at location: CGPoint) {
        guard longPress == nil, !twoFingers.isOpen, videoRect.contains(convert(location, from: nil)),
              let (x, y, w, h) = mappedPosition(location) else { return leaveHover() }
        guard hovered?.x != x || hovered?.y != y else { return }
        hovered = (x, y)
        onControl?(ScrcpyControlEncoder.hover(x: x, y: y, screenWidth: w, screenHeight: h))
    }

    /// The pointer left the picture, or a finger takes its place.
    func leaveHover() {
        guard let (x, y) = hovered else { return }
        hovered = nil
        guard videoSize.width > 0, videoSize.height > 0 else { return }
        onControl?(ScrcpyControlEncoder.hover(
            x: x, y: y, screenWidth: UInt16(clamping: Int(videoSize.width.rounded())),
            screenHeight: UInt16(clamping: Int(videoSize.height.rounded())), leaves: true))
    }

    // MARK: - The mouse's back button

    public override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 3 { onBackButton?() } else { super.otherMouseDown(with: event) }
    }
}
