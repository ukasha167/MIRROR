import AppKit
import MirrorRenderer

/// Everything in a phone window: the picture with its round corners, and the toolbar above it.
final class ChromeView: NSView {
    /// Holds the picture and all that lies over it.
    let picture = NSView()
    let toolbar: ToolbarView
    let reveal: ToolbarReveal
    /// A change of its `drawer` goes with one of the window's width, which places everything.
    var edges: ChromeEdges
    /// How far the drawer is out, in points. Its content hangs from the sheet's right end and comes out from behind the phone.
    var drawerShown: CGFloat = 0 { didSet { if drawerShown != oldValue { place() } } }
    let drawer = DrawerView()
    /// Files are over the window.
    private(set) lazy var lift = PictureLift(picture) { MotionSettings.reducesMotion }
    private let hover = HoverZone()
    let resizer = ResizeRing()
    /// Files dropped where the picture of an app does not take them. When nil, nothing here takes files.
    var onDropFiles: (([URL], CGPoint) -> Void)? { didSet { if onDropFiles != nil { registerForDraggedTypes([.fileURL]) } } }

    /// The corner radius of the phone's screen, in points of this window.
    var phoneCorner = ChromeLayout.corner { didSet { if phoneCorner != oldValue { place() } } }

    /// There is no picture, and the glass of the connect screen shows what is behind the window.
    var isClear = false { didSet { if isClear != oldValue { colour() } } }

    var isFullScreen = false {
        didSet {
            guard isFullScreen != oldValue else { return }
            reveal.hideNow()
            toolbar.comesFromAbove = isFullScreen
            toolbar.isSheet = edges.isSheet && !isFullScreen
            // Outside full screen the toolbar comes out from behind the picture.
            addSubview(toolbar, positioned: isFullScreen ? .above : .below, relativeTo: isFullScreen ? picture : drawer)
            place()
            colour()
        }
    }

    init(buttons: [NavigationButtons.Button], reveal: ToolbarReveal = ToolbarReveal(), edges: ChromeEdges = .pill) {
        toolbar = ToolbarView(buttons: buttons)
        toolbar.isSheet = edges.isSheet
        drawer.isHidden = true
        self.edges = edges
        self.reveal = reveal
        super.init(frame: .zero)
        wantsLayer = true
        picture.wantsLayer = true
        picture.layer?.masksToBounds = true
        picture.layer?.cornerCurve = .continuous
        for view in [toolbar, drawer, picture, hover, resizer] { addSubview(view) }
        hover.onChange = { [weak self] in self?.reveal.set(.pointer, $0) }
        toolbar.onFocus = { [weak self] in self?.reveal.set(.keyboard, $0) }
        reveal.onChange = { [weak self] in
            self?.toolbar.show($0)
            self?.place()
        }
        // The window has no more room than its edges.
        lift.room = { [weak self] in
            guard let self, !self.isFullScreen else { return .zero }
            return CGSize(width: self.edges.side, height: self.edges.bottom)
        }
        colour()
        Contrast.follow(self, #selector(colour))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        place()
    }

    private func place() {
        let layout = ChromeLayout(bounds: bounds, isFullScreen: isFullScreen, isShown: toolbar.isShown, edges: edges, drawer: drawerShown, corner: phoneCorner)
        for (view, frame) in [(picture, layout.picture), (toolbar, layout.toolbar), (hover, layout.hover)] where view.frame != frame {
            view.frame = frame
        }
        toolbar.drawer = drawerShown
        drawer.frame = CGRect(x: layout.picture.maxX, y: 0, width: max(0, layout.toolbar.maxX - layout.picture.maxX), height: bounds.height)
        picture.layer?.cornerRadius = layout.corner
        // The sheet is the window, so it has a window's corners. Rounder ones would cut the buttons.
        if toolbar.isSheet { toolbar.corner = ChromeLayout.windowCorner }
        resizer.isHidden = !edges.isSheet || isFullScreen
        resizer.frame = bounds
        resizer.follow(layout.picture, corner: layout.corner)
        picture.layer?.borderWidth = isFullScreen ? 0 : ChromeLayout.edge
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        colour()
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard onDropFiles != nil, !files(sender).isEmpty else { return [] }
        lift.set(.frame, true)
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { lift.set(.frame, false) }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let files = files(sender)
        lift.set(.frame, false)
        guard let onDropFiles, !files.isEmpty else { return false }
        onDropFiles(files, sender.draggingLocation)
        return true
    }

    private func files(_ sender: any NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    @objc private func colour() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        picture.layer?.borderColor = CGColor(gray: isDark ? 1 : 0, alpha: Contrast.isIncreased() ? 1 : 0.25)
        picture.layer?.backgroundColor = isClear ? .clear : .black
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
