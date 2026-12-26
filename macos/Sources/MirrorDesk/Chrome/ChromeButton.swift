import AppKit

/// A button of the toolbar. It works on the first click in a window that is not in front, as title
/// bar buttons do, and it takes the keyboard only when something other than a click gives it.
class ChromeButton: NSButton {
    var onPress: () -> Void = {}
    var onFocus: (Bool) -> Void = { _ in }
    /// Returns true when it used the key.
    var onKey: (NSEvent) -> Bool = { _ in false }

    init(label: String) {
        super.init(frame: .zero)
        title = ""
        target = self
        action = #selector(pressed)
        // VoiceOver sees a button's cell, not its view.
        cell?.setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func pressed() { onPress() }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { NSApp?.currentEvent?.type != .leftMouseDown }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        onFocus(true)
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        onFocus(false)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if !onKey(event) { super.keyDown(with: event) }
    }
}

extension ChromeButton {
    /// Home, App switcher and the like: a symbol, with a background under the pointer.
    static func symbol(_ button: NavigationButtons.Button) -> ChromeButton {
        let view = button == .shelf ? TransferButton(label: button.label) : ChromeButton(label: button.label)
        view.image = NSImage(systemSymbolName: button.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        view.imagePosition = .imageOnly
        view.bezelStyle = .toolbar
        view.showsBorderOnlyWhileMouseInside = true
        view.contentTintColor = .labelColor
        view.toolTip = button.help
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: 30),
            view.heightAnchor.constraint(equalToConstant: 28),
        ])
        return view
    }
}
