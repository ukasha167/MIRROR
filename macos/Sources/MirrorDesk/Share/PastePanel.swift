import AppKit

/// "Pasting from Pixel 7 Pro" beside the pointer, with the progress and Cancel. It takes the keyboard from nobody: the app
/// that pastes is in front and waits.
@MainActor
final class PastePanel {
    private let title: String, name: String
    private var panel: NSPanel?
    private let bar = NSProgressIndicator()
    private let onCancel: () -> Void

    init(_ name: String, from phone: String?, onCancel: @escaping () -> Void) {
        title = words("Pasting from \(phone ?? words("the phone"))")
        (self.name, self.onCancel) = (name, onCancel)
    }

    func show(_ fraction: Double) {
        if panel == nil { open() }
        bar.doubleValue = fraction
        panel?.displayIfNeeded()
    }

    func close() {
        panel?.close()
        panel = nil
    }

    /// Clicks reach Mirror's windows while the app that pastes waits. Keys stay in the queue.
    func handleClicks(until end: Date) {
        while let event = NSApp?.nextEvent(matching: [.leftMouseDown, .leftMouseUp, .leftMouseDragged], until: end, inMode: .default, dequeue: true) {
            NSApp?.sendEvent(event)
        }
    }

    func make() -> NSPanel {
        let head = NSTextField(labelWithString: title), file = NSTextField(labelWithString: name)
        head.font = .systemFont(ofSize: 13, weight: .semibold)
        file.font = .systemFont(ofSize: 11)
        file.textColor = .secondaryLabelColor
        for label in [head, file] {
            label.lineBreakMode = .byTruncatingMiddle
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        (bar.isIndeterminate, bar.maxValue) = (false, 1)
        bar.setAccessibilityLabel(title)
        let cancel = FirstClickButton(title: words("Cancel"), target: self, action: #selector(stop))
        cancel.controlSize = .small
        cancel.makeCapsule()
        let row = NSStackView(views: [bar, cancel])
        row.spacing = 8
        let all = NSStackView(views: [head, file, row])
        all.orientation = .vertical
        all.alignment = .leading
        all.spacing = 4
        all.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        all.translatesAutoresizingMaskIntoConstraints = false
        let back = NSVisualEffectView()
        (back.material, back.state, back.wantsLayer) = (.hudWindow, .active, true)
        back.layer?.cornerRadius = 16
        back.layer?.masksToBounds = true
        back.addSubview(all)
        NSLayoutConstraint.activate([
            all.leadingAnchor.constraint(equalTo: back.leadingAnchor), all.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            all.topAnchor.constraint(equalTo: back.topAnchor), all.bottomAnchor.constraint(equalTo: back.bottomAnchor),
            back.widthAnchor.constraint(equalToConstant: 280), row.widthAnchor.constraint(equalTo: all.widthAnchor, constant: -28),
        ])
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.title = title
        panel.contentView = back
        panel.setContentSize(back.fittingSize)
        return panel
    }

    private func open() {
        let panel = make(), mouse = NSEvent.mouseLocation, size = panel.frame.size
        let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
        // Below and beside the pointer, on the screen.
        panel.setFrameOrigin(CGPoint(x: max(screen.minX + 8, min(mouse.x + 16, screen.maxX - size.width - 8)),
                                     y: max(screen.minY + 8, min(mouse.y - size.height - 16, screen.maxY - size.height - 8))))
        panel.orderFrontRegardless()
        self.panel = panel
    }

    @objc private func stop() { onCancel() }
}

/// Mirror is not in front when it is needed.
private final class FirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
