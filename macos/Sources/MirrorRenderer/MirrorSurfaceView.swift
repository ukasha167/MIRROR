import AppKit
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
            pinch.screen = videoSize
        }
    }
    public var onControl: (@Sendable (Data) -> Void)?
    /// Files dropped on the view. When nil, the view refuses drops.
    public var onDropFiles: (([URL]) -> Void)?
    /// A swipe back from an edge. The window draws the arrow and goes back.
    public var onBackSwipe: ((BackSwipe) -> Void)?
    /// False: the edges belong to the app, as on Home, which has nothing to go back to.
    public var takesBackSwipes = false
    // See MirrorSurfaceView+Edge.swift.
    var heldClick: HeldClick?
    var heldScroll: HeldScroll?
    private var scroll = TrackpadScrollTranslator(screen: .zero)
    private var pinch = PinchTranslator(screen: .zero)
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
    }

    // MARK: - A display that follows the window

    /// True: the picture always fills the view, since the phone's display takes the view's shape. A
    /// phone's own screen keeps its shape instead, between black bars.
    public var fillsView = false {
        didSet { layerContentsPlacement = fillsView ? .scaleAxesIndependently : .scaleProportionallyToFit }
    }

    /// Tests replace it.
    package var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The view changes its size, and the apps on the display their layout. Until the picture for it
    /// comes, the last one fills the view behind a blur. Reduce Motion leaves the blur out.
    public func holdPicture() {
        if !reducesMotion() { frames.hold() }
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

    /// The picture on screen, very blurred. Nil before the first one.
    package var blurredPicture: CGImage? { frames.shown.flatMap { BlurredCopies.of($0).last } }

    /// No picture in a new size came.
    public func releasePicture() { frames.releaseNow() }

    // MARK: - Covered and minimised windows

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        let name = NSWindow.didChangeOcclusionStateNotification
        let resigned = NSWindow.didResignKeyNotification
        if let window {
            for name in [name, resigned] { NotificationCenter.default.removeObserver(self, name: name, object: window) }
        }
        guard let newWindow else { return }
        // A window that is not on screen yet reports itself as covered, so the state counts only
        // once it changes. Until then pictures are shown.
        NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged), name: name, object: newWindow)
        NotificationCenter.default.addObserver(self, selector: #selector(releaseKeys), name: resigned, object: newWindow)
    }

    @objc private func occlusionChanged(_ notification: Notification) {
        guard let window else { return }
        frames.setVisible(window.occlusionState.contains(.visible))
    }

    // MARK: - File drop

    public override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        onDropFiles != nil && !droppedFiles(sender).isEmpty ? .copy : []
    }

    public override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = droppedFiles(sender)
        guard let onDropFiles, !urls.isEmpty else { return false }
        onDropFiles(urls)
        return true
    }

    private func droppedFiles(_ sender: any NSDraggingInfo) -> [URL] {
        let objects = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return objects as? [URL] ?? []
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if !edgeDown(event) { press(event) }
    }

    func press(_ event: NSEvent) {
        emitTouch(action: .down, event: event, pressure: 1.0, actionButton: ScrcpyControlEncoder.primaryButtonMask, buttons: ScrcpyControlEncoder.primaryButtonMask)
    }

    public override func mouseDragged(with event: NSEvent) {
        if edgeDragged(event) { return }
        emitTouch(action: .move, event: event, pressure: 1.0, actionButton: 0, buttons: ScrcpyControlEncoder.primaryButtonMask)
    }

    public override func mouseUp(with event: NSEvent) {
        if edgeUp() { return }
        emitTouch(action: .up, event: event, pressure: 0.0, actionButton: ScrcpyControlEncoder.primaryButtonMask, buttons: 0)
    }

    public override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        ScrcpyControlEncoder.backOrScreenOnTap().forEach { onControl?($0) }
    }

    public override func scrollWheel(with event: NSEvent) {
        if edgeScrolled(event) { return }
        scroll(Self.phase(of: event), at: event.locationInWindow, by: CGVector(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY))
    }

    /// `location` in the window, `delta` in points or, for a mouse wheel, in lines.
    package func scroll(_ phase: TrackpadScrollTranslator.Phase, at location: CGPoint, by delta: CGVector) {
        guard let (x, y, w, h) = mappedPosition(location) else { return }
        let fit = videoRect
        // Points to phone pixels, so content moves under the fingers at the same speed.
        let scale = fit.width > 0 ? CGFloat(w) / fit.width : 1
        let outputs = scroll.handle(
            phase: phase,
            location: CGPoint(x: CGFloat(x), y: CGFloat(y)),
            delta: CGVector(dx: delta.dx * scale, dy: delta.dy * scale),
            wheelDelta: delta
        )
        for output in outputs {
            switch output {
            case .touch(let action, let p):
                onControl?(ScrcpyControlEncoder.injectTouch(
                    action: action, pointerId: TrackpadScrollTranslator.fingerPointerId,
                    x: Int32(p.x.rounded()), y: Int32(p.y.rounded()), screenWidth: w, screenHeight: h,
                    pressure: action == .up ? 0 : 1, actionButton: 0, buttons: 0))
            case .wheel(let dx, let dy, let p):
                onControl?(ScrcpyControlEncoder.injectScroll(
                    x: Int32(p.x), y: Int32(p.y), screenWidth: w, screenHeight: h,
                    horizontalScroll: dx, verticalScroll: dy))
            }
        }
    }

    public override func magnify(with event: NSEvent) {
        guard let (x, y, w, h) = mappedPosition(from: event) else { return }
        let phase: PinchTranslator.Phase
        if event.phase.contains(.began) { phase = .began }
        else if event.phase.contains(.ended) || event.phase.contains(.cancelled) { phase = .ended }
        else { phase = .changed }
        let fingers = pinch.handle(phase: phase, location: CGPoint(x: CGFloat(x), y: CGFloat(y)),
                                   magnification: event.magnification)
        for finger in fingers {
            onControl?(ScrcpyControlEncoder.injectTouch(
                action: finger.action, pointerId: finger.pointerId,
                x: Int32(finger.point.x.rounded()), y: Int32(finger.point.y.rounded()),
                screenWidth: w, screenHeight: h,
                pressure: finger.action == .up ? 0 : 1, actionButton: 0, buttons: 0))
        }
    }

    static func phase(of event: NSEvent) -> TrackpadScrollTranslator.Phase {
        if !event.momentumPhase.isEmpty { return .momentum }
        let p = event.phase
        // mayBegin means fingers rest without moving; pressing then would read as a tap.
        if p.contains(.mayBegin) { return .momentum }
        if p.contains(.began) { return .began }
        if p.contains(.changed) { return .changed }
        if p.contains(.ended) { return .ended }
        if p.contains(.cancelled) { return .cancelled }
        return .none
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
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "v" {
            if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
                onControl?(ScrcpyControlEncoder.setClipboard(text, paste: true))
            }
            return
        }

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
        release(event.keyCode, meta: ScrcpyControlEncoder.androidMetaState(from: flags))
    }

    /// macOS reports no release of a key while Command is down. So all go up with Command. One that the
    /// user still holds goes down again with its next repeat.
    public override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        if Self.commandKeys.contains(event.keyCode), !event.modifierFlags.contains(.command) { releaseKeys() }
    }

    private static let commandKeys: Set<UInt16> = [54, 55]

    /// The release of a held key goes to whoever has the keyboard next, not to this view.
    public override func resignFirstResponder() -> Bool {
        releaseKeys()
        return super.resignFirstResponder()
    }

    @objc private func releaseKeys() {
        for key in pressedKeys.keys.sorted() { release(key) }
    }

    /// Does nothing for a key that the phone does not hold, so there is one release for each press.
    private func release(_ key: UInt16, meta: Int32 = 0) {
        guard let keycode = pressedKeys.removeValue(forKey: key) else { return }
        onControl?(ScrcpyControlEncoder.injectKeycode(action: .up, keycode: keycode, repeatCount: 0, metaState: meta))
    }

    private func emitTouch(action: ScrcpyControlEncoder.TouchAction, event: NSEvent, pressure: Float, actionButton: UInt32, buttons: UInt32) {
        guard let (x, y, w, h) = mappedPosition(from: event) else { return }
        onControl?(ScrcpyControlEncoder.injectTouch(action: action, x: x, y: y, screenWidth: w, screenHeight: h, pressure: pressure, actionButton: actionButton, buttons: buttons))
    }

    private func mappedPosition(from event: NSEvent) -> (Int32, Int32, UInt16, UInt16)? { mappedPosition(event.locationInWindow) }

    private func mappedPosition(_ location: CGPoint) -> (Int32, Int32, UInt16, UInt16)? {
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
