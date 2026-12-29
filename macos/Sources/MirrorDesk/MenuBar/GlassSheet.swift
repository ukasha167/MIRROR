import AppKit
import MirrorRenderer

/// A round piece of glass under an icon in the menu bar, as Control Centre has. A popover has an arrow and small corners,
/// and offers no others. It goes when the user clicks elsewhere, presses Escape or goes to another window.
@MainActor
final class GlassSheet: NSPanel {
    static let corner: CGFloat = 30
    private static let gap: CGFloat = 6
    /// Glass in a window with the keyboard draws a shadow of its own. Without room around it the window cuts that off
    /// square, and its own shadow then follows the square. Above there is only the gap: the icon keeps its clicks.
    private static let room = {
        if #available(macOS 26.0, *) { return NSEdgeInsets(top: gap, left: 40, bottom: 40, right: 40) }
        return NSEdgeInsetsZero
    }()
    var onClose: () -> Void = {}
    /// Clicks in here are the owner's, such as on the icon that closes the sheet.
    private weak var anchor: NSView?
    private var monitors: [Any] = []
    private var isClosing = false
    private let glass: NSView

    init(_ controller: NSViewController) {
        glass = Self.glass(around: controller.view)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = Self.room.left == 0
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
        title = "Mirror"
        autorecalculatesKeyViewLoop = true
        let holder = NSViewController()
        holder.view = Self.surround(glass)
        holder.addChild(controller)
        contentViewController = holder
    }

    override var canBecomeKey: Bool { true }

    private static func surround(_ sheet: NSView) -> NSView {
        let all = NSView()
        sheet.translatesAutoresizingMaskIntoConstraints = false
        all.addSubview(sheet)
        NSLayoutConstraint.activate([
            sheet.leadingAnchor.constraint(equalTo: all.leadingAnchor, constant: room.left), sheet.trailingAnchor.constraint(equalTo: all.trailingAnchor, constant: -room.right),
            sheet.topAnchor.constraint(equalTo: all.topAnchor, constant: room.top), sheet.bottomAnchor.constraint(equalTo: all.bottomAnchor, constant: -room.bottom),
        ])
        return all
    }

    /// The window around a sheet at `place`.
    static func frame(around place: CGRect) -> CGRect {
        CGRect(x: place.minX - room.left, y: place.minY - room.bottom, width: place.width + room.left + room.right, height: place.height + room.top + room.bottom)
    }

    private static func glass(around content: NSView) -> NSView {
        content.translatesAutoresizingMaskIntoConstraints = false
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = corner
            glass.contentView = content
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .popover
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = corner
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true
        blur.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: blur.leadingAnchor), content.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
            content.topAnchor.constraint(equalTo: blur.topAnchor), content.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
        ])
        return blur
    }

    /// Under `anchor`, in the middle where the screen has room for that.
    static func place(_ size: CGSize, under anchor: CGRect, on screen: CGRect) -> CGRect {
        let x = max(screen.minX + gap, min(anchor.midX - size.width / 2, screen.maxX - gap - size.width))
        return CGRect(x: x.rounded(), y: (anchor.minY - gap - size.height).rounded(), width: size.width, height: size.height)
    }

    func show(under anchor: NSView) {
        guard let window = anchor.window, let screen = window.screen ?? NSScreen.main else { return }
        self.anchor = anchor
        contentView?.layoutSubtreeIfNeeded()
        let place = Self.frame(around: Self.place(glass.fittingSize, under: window.convertToScreen(anchor.convert(anchor.bounds, to: nil)), on: screen.frame))
        setFrame(MotionSettings.reducesMotion ? place : place.offsetBy(dx: 0, dy: 8), display: true)
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
            animator().setFrame(place, display: true)
        }
        watch()
    }

    /// Its content may become higher while it is open. The upper end stays.
    override func setContentSize(_ size: NSSize) {
        let top = frame.maxY
        super.setContentSize(size)
        setFrameTopLeftPoint(CGPoint(x: frame.minX, y: top))
    }

    private func watch() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let other = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) { monitors.append(other) }
        if let own = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, let window = event.window, window !== self.anchor?.window else { return }
                // The shadow is not the sheet.
                if window !== self || !self.glass.frame.contains(event.locationInWindow) { self.close() }
            }
            return event
        }) { monitors.append(own) }
    }

    override func cancelOperation(_ sender: Any?) { close() }

    override func resignKey() {
        super.resignKey()
        // During a drag out of it the sheet stays: the drag needs its window.
        if NSEvent.pressedMouseButtons == 0 { close() }
    }

    override func close() {
        guard !isClosing else { return }
        isClosing = true
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
        onClose()
    }

    private func end() {
        super.close()
        contentViewController = nil
    }
}
