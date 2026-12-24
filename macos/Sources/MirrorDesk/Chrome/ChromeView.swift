import AppKit

/// Everything in a phone window: the picture with its round corners, and the toolbar above it.
final class ChromeView: NSView {
    /// Holds the picture and all that lies over it.
    let picture = NSView()
    let toolbar: ToolbarView
    let reveal: ToolbarReveal
    private let hover = HoverZone()

    var isFullScreen = false {
        didSet {
            guard isFullScreen != oldValue else { return }
            reveal.hideNow()
            toolbar.comesFromAbove = isFullScreen
            // Outside full screen the toolbar comes out from behind the picture.
            addSubview(toolbar, positioned: isFullScreen ? .above : .below, relativeTo: picture)
            place()
            colour()
        }
    }

    init(buttons: [NavigationButtons.Button], reveal: ToolbarReveal = ToolbarReveal()) {
        toolbar = ToolbarView(buttons: buttons)
        self.reveal = reveal
        super.init(frame: .zero)
        wantsLayer = true
        picture.wantsLayer = true
        picture.layer?.masksToBounds = true
        picture.layer?.cornerCurve = .continuous
        picture.layer?.backgroundColor = .black
        for view in [toolbar, picture, hover] { addSubview(view) }
        hover.onChange = { [weak self] in self?.reveal.set(.pointer, $0) }
        toolbar.onFocus = { [weak self] in self?.reveal.set(.keyboard, $0) }
        reveal.onChange = { [weak self] in
            self?.toolbar.show($0)
            self?.place()
        }
        // The shadow of a clear window follows what is in it, but only when told.
        toolbar.onSettled = { [weak self] in self?.window?.invalidateShadow() }
        colour()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        place()
    }

    private func place() {
        let layout = ChromeLayout(bounds: bounds, isFullScreen: isFullScreen, isShown: toolbar.isShown)
        for (view, frame) in [(picture, layout.picture), (toolbar, layout.toolbar), (hover, layout.hover)] where view.frame != frame {
            view.frame = frame
        }
        picture.layer?.cornerRadius = layout.corner
        picture.layer?.borderWidth = isFullScreen ? 0 : ChromeLayout.edge
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        colour()
    }

    private func colour() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        picture.layer?.borderColor = isDark ? CGColor(gray: 1, alpha: 0.25) : CGColor(gray: 0, alpha: 0.25)
        layer?.backgroundColor = isFullScreen ? .black : .clear
    }
}

/// Tells when the pointer comes and goes. It asks for no movement, so a pointer that moves inside or
/// rests costs nothing. Clicks go through it.
private final class HoverZone: NSView {
    var onChange: (Bool) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // Always active: a window behind others must show its buttons too, as a title bar does.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func mouseEntered(with event: NSEvent) { onChange(true) }
    override func mouseExited(with event: NSEvent) { onChange(false) }
}
