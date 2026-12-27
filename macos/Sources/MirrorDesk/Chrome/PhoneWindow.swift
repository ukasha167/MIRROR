import AppKit

/// The window of a phone or an app. For macOS it is an ordinary window with a title bar, so full
/// screen, tiling, the Window menu and Mission Control work, but the title bar is empty and clear.
final class PhoneWindow: NSWindow {
    /// Returns true when it used the key.
    var onShortcut: (NSEvent) -> Bool = { _ in false }
    /// Called on interactive clicks, keys, scrolls and trackpad gestures to reset the idle timer.
    var onUserActivity: () -> Void = {}
    /// The buttons that stand in for the title bar's.
    weak var buttons: WindowButtons?

    init(picture: CGSize, edges: ChromeEdges = .pill) {
        super.init(contentRect: CGRect(origin: .zero, size: edges.window(for: picture)),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        for button in [ButtonType.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(button)?.isHidden = true }
        isOpaque = false
        backgroundColor = .clear
        // The shadow of a clear window follows what is in it. macOS would work it out again for each video
        // frame, which nearly doubles the GPU time.
        hasShadow = false
        collectionBehavior = [.fullScreenPrimary]
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel, .magnify, .rotate:
            onUserActivity()
        default:
            break
        }
        super.sendEvent(event)
    }

    /// Views first, then the window's own shortcuts, then the main menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        super.performKeyEquivalent(with: event) || onShortcut(event)
    }

    // These would press the title bar's buttons, which are hidden.
    override func performMiniaturize(_ sender: Any?) { miniaturize(sender) }
    override func performZoom(_ sender: Any?) { zoom(sender) }

    override func accessibilityCloseButton() -> Any? { buttons?.buttons[0].cell }
    override func accessibilityMinimizeButton() -> Any? { buttons?.buttons[1].cell }
    override func accessibilityZoomButton() -> Any? { buttons?.buttons[2].cell }
}
