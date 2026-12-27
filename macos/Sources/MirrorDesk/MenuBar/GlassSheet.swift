import AppKit
import MirrorRenderer

/// A round piece of glass under an icon in the menu bar, as Control Centre has. A popover has an arrow and small corners,
/// and offers no others. It goes when the user clicks elsewhere, presses Escape or goes to another window.
@MainActor
final class GlassSheet: NSPanel {
    static let corner: CGFloat = 30
    private static let gap: CGFloat = 6
    var onClose: () -> Void = {}
    /// Clicks in here are the owner's, such as on the icon that closes the sheet.
    private weak var anchor: NSView?
    private var monitors: [Any] = []
    private var isClosing = false

    init(_ controller: NSViewController) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
        title = "Mirror"
        autorecalculatesKeyViewLoop = true
        let holder = NSViewController()
        holder.view = Self.glass(around: controller.view)
        holder.addChild(controller)
        contentViewController = holder
    }

    override var canBecomeKey: Bool { true }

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
        let size = contentView?.fittingSize ?? .zero
        let place = Self.place(size, under: window.convertToScreen(anchor.convert(anchor.bounds, to: nil)), on: screen.frame)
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
                guard let self, let window = event.window, window !== self, window !== self.anchor?.window else { return }
                self.close()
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
