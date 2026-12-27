import AppKit

/// The part of the sheet beside the phone. It shows as much of its content as has come out from behind the phone.
final class DrawerView: NSView {
    static let width: CGFloat = 248

    private let title = NSTextField(labelWithString: words("Recent Files"))
    private var content: NSView?

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        addSubview(title)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(words("Recent files"))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Nil: the drawer is shut.
    func show(_ view: NSView?) {
        isHidden = view == nil
        guard view !== content else { return }
        content?.removeFromSuperview()
        content = view
        if let view {
            view.translatesAutoresizingMaskIntoConstraints = true
            addSubview(view)
            place()
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        place()
    }

    /// Everything keeps its size and moves with the right end.
    private func place() {
        let left = bounds.width - Self.width, top = ChromeEdges.sheet.top
        title.sizeToFit()
        title.setFrameOrigin(CGPoint(x: isRightToLeft ? bounds.width - 16 - title.frame.width : left + 16, y: bounds.height - (top + title.frame.height) / 2))
        content?.frame = CGRect(x: left, y: 0, width: Self.width, height: max(0, bounds.height - top))
    }

    /// Around the files it is the sheet, which moves the window.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self || hit === title ? nil : hit
    }
}
