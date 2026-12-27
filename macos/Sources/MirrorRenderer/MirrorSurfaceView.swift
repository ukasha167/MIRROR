import AppKit
import MirrorLink
import QuartzCore

/// Shows the phone's picture and turns mouse, trackpad and keyboard events into control messages.
/// Coordinates start at the top left, as on the phone.
public final class MirrorSurfaceView: NSView {
    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }

    private let pictureLayer = CALayer()
    /// Takes the decoded pictures, from any thread.
    public let frames: MirrorFrameSink
    public var videoSize: CGSize = .zero {
        didSet {
            scroll.screen = videoSize
            twoFingers.screen = videoSize
        }
    }
    public var onControl: (@Sendable (Data) -> Void)?
    /// One step of a gesture with two fingers, and the same step as plain touches, for an older helper.
    /// When nil, `onControl` gets the touches.
    public var onTrackpad: (@Sendable (TrackpadStep, [Data]) -> Void)?
    /// Typing. See MirrorSurfaceView+Text.swift and MirrorSurfaceView+Keys.swift.
    public var onText: ((TextInput) -> Void)?
    var phoneText = PhoneText()
    var hardKeys = HardKeyState()
    package let secureInput = SecureInput()
    /// The keys go to this view when its window has them.
    var hasFocus = false
    /// The key press that the Mac's text input works on.
    var typedKey: NSEvent?
    /// The dots per inch of the phone's display, when the Mac chose it.
    public var density: (() -> Int?)?
    // See MirrorSurfaceView+Drag.swift.
    /// Takes files that are dropped on the view. When nil, the view refuses them.
    public weak var drops: (any SurfaceDrops)?
    var dropIsTaken = false {
        didSet { if dropIsTaken != oldValue { onDragOver(dropIsTaken) } }
    }
    /// Files that this view takes are over it, or not any more.
    public var onDragOver: (Bool) -> Void = { _ in }
    /// Where they were let go, in the window.
    public var onDropped: ([URL], CGPoint) -> Void = { _, _ in }
    var lastDrop = CGPoint.zero
    /// Gets each movement with a button down. True: it is not for the phone.
    public var onDragOut: (NSEvent) -> Bool = { _ in false }
    /// Tests replace it.
    var pasteboard = NSPasteboard.general
    /// Command-V for what cannot be typed. False: the view pastes text by itself.
    public var onPaste: () -> Bool = { false }
    public var onDragOutUp: () -> Bool = { false }
    /// A swipe back from an edge. The window draws the arrow and goes back.
    public var onBackSwipe: ((BackSwipe) -> Void)?
    /// False: the edges belong to the app, as on Home, which has nothing to go back to.
    public var takesBackSwipes = false
    /// Runs before a click, a key or a scroll goes to the phone.
    public var onInput: () -> Void = {}
    // See MirrorSurfaceView+Edge.swift.
    var heldClick: HeldClick?
    var heldScroll: HeldScroll?
    // See MirrorSurfaceView+Press.swift.
    var longPress: LongPress?
    var pressed: Press?
    /// Where the pointer hovers, in the phone's pixels.
    var hovered: (x: Int32, y: Int32)?
    /// The back button of a mouse.
    public var onBackButton: (() -> Void)?
    // See MirrorSurfaceView+Scroll.swift.
    /// Asked at each step, so that a change in the settings counts at once.
    public var scrolling: () -> ScrollSettings = { ScrollSettings() }
    var scroll = TrackpadScrollTranslator(screen: .zero)
    var touchpad = TouchpadScroller()
    var twoFingers = TwoFingers(screen: .zero)
    /// The keys that the phone holds down: the Mac's key code and Android's.
    private var pressedKeys: [UInt16: Int32] = [:]

    public override init(frame frameRect: NSRect) {
        frames = MirrorFrameSink(layer: pictureLayer)
        super.init(frame: frameRect)
        setupLayer()
    }

    required init?(coder: NSCoder) {
        frames = MirrorFrameSink(layer: pictureLayer)
        super.init(coder: coder)
        setupLayer()
    }

    private func setupLayer() {
        wantsLayer = true
        pictureLayer.isOpaque = true
        pictureLayer.backgroundColor = NSColor.black.cgColor
        layer = pictureLayer
        // AppKit must not draw into this layer: that would replace the picture. The placement
        // sets the layer's contentsGravity to resizeAspect.
        layerContentsRedrawPolicy = .never
        layerContentsPlacement = .scaleProportionallyToFit
        registerForDraggedTypes([.fileURL])
        pressureConfiguration = NSPressureConfiguration(pressureBehavior: .primaryDeepClick)
    }

    /// Without a text field no input method takes the keys.
    public override var inputContext: NSTextInputContext? { phoneText.isActive ? super.inputContext : nil }

    // MARK: - A display that follows the window

    /// True: the picture always fills the view, since the phone's display takes the view's shape. A
    /// phone's own screen keeps its shape instead, between black bars.
    public var fillsView = false {
        didSet { layerContentsPlacement = fillsView ? .scaleAxesIndependently : .scaleProportionallyToFit }
    }

    /// Tests replace it.
    package var reducesMotion: () -> Bool = { MotionSettings.reducesMotion }

    /// The view changes its size, and the apps on the display their layout. Until the picture for it
    /// comes, the last one fills the view behind a blur. Reduce Motion leaves the blur out.
    /// `isLost`: the connection broke.
    public func holdPicture(isLost: Bool = false) {
        if !reducesMotion() { frames.hold(isLost: isLost) }
    }

    /// The phone was asked for a display of `size`, in pixels.
    public func releasePicture(at size: CGSize) { frames.release(at: size) }

    /// The first picture of a session comes in blurred and gets sharp.
    public func sharpenPicture() { if !reducesMotion() { frames.sharpen() } }

    /// The app on screen goes Home.
    package func leaveApp() { frames.leaveApp() }

    /// `cover` hides everything until the phone shows Home, or until `stopAwaitingHome`.
    package func awaitHome(behind cover: CGImage, like home: HomeStill?) {
        if !reducesMotion() { frames.awaitHome(behind: cover, like: home?.sample) }
    }

    package func stopAwaitingHome() { frames.stopAwaitingHome() }

    /// No picture in a new size came.
    /// `isBack`: the connection is.
    public func releasePicture(isBack: Bool = false) { frames.releaseNow(isBack: isBack) }

    // MARK: - Covered and minimised windows

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        let name = NSWindow.didChangeOcclusionStateNotification
        let resigned = NSWindow.didResignKeyNotification
        let became = NSWindow.didBecomeKeyNotification
        secureInput.set(false)
        if let window {
            for name in [name, resigned, became] { NotificationCenter.default.removeObserver(self, name: name, object: window) }
        }
        guard let newWindow else { return }
        // A window that is not on screen yet reports itself as covered, so the state counts only
        // once it changes. Until then pictures are shown.
        NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged), name: name, object: newWindow)
        NotificationCenter.default.addObserver(self, selector: #selector(resignedKey), name: resigned, object: newWindow)
        NotificationCenter.default.addObserver(self, selector: #selector(protectTyping), name: became, object: newWindow)
    }

    @objc private func occlusionChanged(_ notification: Notification) {
        guard let window else { return }
        frames.setVisible(window.occlusionState.contains(.visible))
    }

    // MARK: - Mouse

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        endMark()
        cancelLongPress()
        if event.modifierFlags.contains(.control) { return beginLongPress(.left, event) }
        if !edgeDown(event) { press(event) }
    }

    func press(_ event: NSEvent) {
        onInput()
        leaveHover()
        notePress(event)
        emitTouch(action: .down, event: event, pressure: 1.0, actionButton: ScrcpyControlEncoder.primaryButtonMask, buttons: ScrcpyControlEncoder.primaryButtonMask)
    }

    public override func mouseDragged(with event: NSEvent) {
        if onDragOut(event) || longPressDragged(.left, event) || edgeDragged(event) { return }
        noteDrag(event)
        emitTouch(action: .move, event: event, pressure: 1.0, actionButton: 0, buttons: ScrcpyControlEncoder.primaryButtonMask)
    }

    public override func mouseUp(with event: NSEvent) {
        if onDragOutUp() || longPressUp(.left, event) || edgeUp() { return }
        pressed = nil
        emitTouch(action: .up, event: event, pressure: 0.0, actionButton: ScrcpyControlEncoder.primaryButtonMask, buttons: 0)
    }

    /// Where the video sits inside the view (the layer letterboxes with `.resizeAspect`).
    var videoRect: CGRect {
        guard !fillsView, videoSize.width > 0, videoSize.height > 0 else { return bounds }
        let scale = min(bounds.width / videoSize.width, bounds.height / videoSize.height)
        let size = CGSize(width: videoSize.width * scale, height: videoSize.height * scale)
        return CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    public override func keyDown(with event: NSEvent) {
        if !event.isARepeat { onInput() }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "v" {
            if pasteAsText() || onPaste() { return }
            if let text = pasteboard.string(forType: .string), !text.isEmpty {
                onControl?(ScrcpyControlEncoder.setClipboard(text, paste: true))
            }
            return
        }
        if phoneText.isActive { return type(event) }
        if pressHard(event) { return }

        if !flags.contains(.command), !flags.contains(.control),
           let chars = event.characters, !chars.isEmpty,
           let scalar = chars.unicodeScalars.first,
           scalar.value >= 0x20 && scalar.value != 0x7F && !(0xF700...0xF8FF).contains(scalar.value) {
            onControl?(ScrcpyControlEncoder.injectText(chars))
            return
        }

        if let keycode = ScrcpyControlEncoder.androidKeyCode(macKeyCode: event.keyCode, charactersIgnoringModifiers: event.charactersIgnoringModifiers) {
            let meta = ScrcpyControlEncoder.androidMetaState(from: flags)
            // While Command is down macOS reports no release, so a second Cmd-C comes without one.
            if !event.isARepeat { release(event.keyCode) }
            let isRepeat = pressedKeys.updateValue(keycode, forKey: event.keyCode) != nil
            onControl?(ScrcpyControlEncoder.injectKeycode(action: .down, keycode: keycode, repeatCount: isRepeat ? 1 : 0, metaState: meta))
        }
    }

    /// A key that went down somewhere else, such as Return on a toolbar button, is not the phone's.
    public override func keyUp(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        send(hardKeys.release(event.keyCode))
        release(event.keyCode, meta: ScrcpyControlEncoder.androidMetaState(from: flags))
    }

    /// macOS reports no release of a key while Command is down. So all go up with Command. One that the
    /// user still holds goes down again with its next repeat.
    public override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        send(hardKeys.modifiers(event.modifierFlags, inText: phoneText.isActive))
        if Self.commandKeys.contains(event.keyCode), !event.modifierFlags.contains(.command) { releaseKeys() }
    }

    private static let commandKeys: Set<UInt16> = [54, 55]

    public override func becomeFirstResponder() -> Bool {
        hasFocus = super.becomeFirstResponder()
        protectTyping()
        return hasFocus
    }

    /// The release of a held key goes to whoever has the keyboard next, not to this view.
    public override func resignFirstResponder() -> Bool {
        releaseKeys()
        endMark()
        hasFocus = !super.resignFirstResponder()
        protectTyping()
        return !hasFocus
    }

    @objc private func resignedKey() {
        releaseKeys()
        secureInput.set(false)
    }

    private func releaseKeys() {
        send(hardKeys.releaseAll())
        for key in pressedKeys.keys.sorted() { release(key) }
    }

    /// Does nothing for a key that the phone does not hold, so there is one release for each press.
    private func release(_ key: UInt16, meta: Int32 = 0) {
        guard let keycode = pressedKeys.removeValue(forKey: key) else { return }
        onControl?(ScrcpyControlEncoder.injectKeycode(action: .up, keycode: keycode, repeatCount: 0, metaState: meta))
    }

    private func emitTouch(action: ScrcpyControlEncoder.TouchAction, event: NSEvent, pressure: Float, actionButton: UInt32, buttons: UInt32) {
        guard let (x, y, w, h) = mappedPosition(from: event) else { return }
        onControl?(ScrcpyControlEncoder.injectTouch(action: action, pointerId: ScrcpyControlEncoder.fingerPointerId, x: x, y: y, screenWidth: w, screenHeight: h, pressure: pressure, actionButton: actionButton, buttons: buttons))
    }

    func mappedPosition(from event: NSEvent) -> (Int32, Int32, UInt16, UInt16)? { mappedPosition(event.locationInWindow) }

    func mappedPosition(_ location: CGPoint) -> (Int32, Int32, UInt16, UInt16)? {
        let wInt = Int(videoSize.width.rounded())
        let hInt = Int(videoSize.height.rounded())
        guard wInt > 0, hInt > 0, bounds.width > 0, bounds.height > 0 else { return nil }
        let local = convert(location, from: nil)
        let fit = videoRect
        guard fit.width > 0, fit.height > 0 else { return nil }
        let nx = max(0.0, min(1.0, (local.x - fit.minX) / fit.width))
        let ny = max(0.0, min(1.0, (local.y - fit.minY) / fit.height))
        let w = UInt16(clamping: wInt)
        let h = UInt16(clamping: hInt)
        let px = Int32(clamping: Int((nx * CGFloat(w)).rounded()))
        let py = Int32(clamping: Int((ny * CGFloat(h)).rounded()))
        return (min(px, Int32(w) - 1), min(py, Int32(h) - 1), w, h)
    }
}
