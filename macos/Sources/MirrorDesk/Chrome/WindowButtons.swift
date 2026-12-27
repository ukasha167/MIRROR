import AppKit

/// Close, minimise and zoom, drawn as macOS draws them. The system's own ones sit in the title bar,
/// which this window hides, and outside it they do not show their symbols under the pointer.
final class WindowButtons: NSView {
    enum Kind: CaseIterable {
        case close, minimize, zoom

        var label: String {
            switch self {
            case .close: words("Close")
            case .minimize: words("Minimize")
            case .zoom: words("Zoom")
            }
        }

        fileprivate var symbol: String {
            switch self {
            case .close: "xmark"
            case .minimize: "minus"
            case .zoom: "plus"
            }
        }

        fileprivate var color: NSColor {
            switch self {
            case .close: NSColor(srgbRed: 1, green: 0.37, blue: 0.34, alpha: 1)
            case .minimize: NSColor(srgbRed: 1, green: 0.74, blue: 0.18, alpha: 1)
            case .zoom: NSColor(srgbRed: 0.16, green: 0.78, blue: 0.25, alpha: 1)
            }
        }

        fileprivate var subrole: NSAccessibility.Subrole {
            switch self {
            case .close: .closeButton
            case .minimize: .minimizeButton
            case .zoom: .zoomButton
            }
        }
    }

    static let side: CGFloat = 14
    static let spacing: CGFloat = 9
    static let size = CGSize(width: 3 * side + 2 * spacing, height: side)

    let buttons: [ChromeButton]
    /// The pointer is over one of them: all three show their symbols.
    fileprivate(set) var isHovered = false { didSet { if isHovered != oldValue { redraw() } } }

    init(onPress: @escaping (Kind) -> Void) {
        buttons = Kind.allCases.map(Light.init)
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        for (index, (kind, button)) in zip(Kind.allCases, buttons).enumerated() {
            button.frame = CGRect(x: CGFloat(index) * (Self.side + Self.spacing), y: 0, width: Self.side, height: Self.side)
            button.onPress = { onPress(kind) }
            addSubview(button)
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: NSSize { Self.size }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    /// They are grey while another window has the keyboard.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            if let window { center.removeObserver(self, name: name, object: window) }
            if let newWindow { center.addObserver(self, selector: #selector(redraw), name: name, object: newWindow) }
        }
    }

    @objc private func redraw() { buttons.forEach { $0.needsDisplay = true } }

    /// Tests replace it: a window that is not on screen is never the key window.
    var isActive: () -> Bool = { false }

    private final class Light: ChromeButton {
        private let kind: Kind

        init(_ kind: Kind) {
            self.kind = kind
            super.init(label: kind.label)
            cell?.setAccessibilitySubrole(kind.subrole)
            isBordered = false
            focusRingType = .exterior
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        private var group: WindowButtons? { superview as? WindowButtons }
        private var circle: NSBezierPath { NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5)) }

        override func draw(_ dirtyRect: NSRect) {
            let isHovered = group?.isHovered == true
            let isColored = isHovered || window?.isKeyWindow == true || group?.isActive() == true
            (isColored ? kind.color : NSColor.tertiaryLabelColor).setFill()
            circle.fill()
            if isHighlighted {
                NSColor.black.withAlphaComponent(0.2).setFill()
                circle.fill()
            }
            guard isHovered || window?.firstResponder === self else { return }
            let look = NSImage.SymbolConfiguration(pointSize: 8, weight: .bold)
                .applying(.init(paletteColors: [NSColor.black.withAlphaComponent(0.6)]))
            guard let symbol = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(look) else { return }
            symbol.draw(in: CGRect(x: bounds.midX - symbol.size.width / 2, y: bounds.midY - symbol.size.height / 2,
                                   width: symbol.size.width, height: symbol.size.height))
        }

        override var focusRingMaskBounds: NSRect { bounds }
        override func drawFocusRingMask() { circle.fill() }
    }
}
