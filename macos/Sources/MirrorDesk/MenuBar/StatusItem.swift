import AppKit
import Combine

/// Mirror's icon in the menu bar. While files move it is a ring with the percent in it. A click opens the panel.
@MainActor
final class StatusItem: NSObject, NSPopoverDelegate {
    /// Also the name of the property below: key-value observing needs both to be the same.
    nonisolated static let key = "showsStatusItem"

    private let dock: DockController
    private var item: NSStatusItem?
    private var popover: NSPopover?
    private var watchers: [AnyCancellable] = []
    private var drawn: (percent: Int, waits: Bool)?
    private static let plain = NSImage(systemSymbolName: "smartphone", accessibilityDescription: nil)

    init(_ dock: DockController) {
        self.dock = dock
        super.init()
        UserDefaults.standard.register(defaults: [Self.key: true])
        UserDefaults.standard.publisher(for: \.showsStatusItem).removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] isShown in MainActor.assumeIsolated { self?.show(isShown) } }.store(in: &watchers)
        dock.desk.transfers.$whole.removeDuplicates().sink { [weak self] whole in MainActor.assumeIsolated { self?.draw(whole) } }.store(in: &watchers)
    }

    private func show(_ isShown: Bool) {
        guard isShown != (item != nil) else { return }
        guard isShown else {
            popover?.performClose(nil)
            if let item { NSStatusBar.system.removeStatusItem(item) }
            return item = nil
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        self.item = item
        drawn = nil
        item.button?.image = Self.plain
        item.button?.setAccessibilityLabel("Mirror")
        draw(dock.desk.transfers.whole)
    }

    /// Each new picture makes macOS draw the menu bar again, so only for a new number.
    private func draw(_ whole: TransferCenter.Whole?) {
        guard let button = item?.button else { return }
        guard let whole else {
            guard drawn != nil else { return }
            drawn = nil
            button.image = Self.plain
            button.toolTip = nil
            return button.setAccessibilityLabel("Mirror")
        }
        guard drawn == nil || drawn! != (whole.percent, whole.waits) else { return }
        drawn = (whole.percent, whole.waits)
        button.image = Self.ring(percent: whole.percent, waits: whole.waits)
        button.toolTip = "\(whole.name): \(whole.percent)%"
        button.setAccessibilityLabel("Mirror, \(whole.name): \(whole.percent)%")
    }

    /// A template, so that the menu bar gives it its colour.
    static func ring(percent: Int, waits: Bool, side: CGFloat = 20) -> NSImage {
        let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { bounds in
            let line: CGFloat = 1.8
            let circle = bounds.insetBy(dx: line / 2, dy: line / 2)
            let track = NSBezierPath(ovalIn: circle)
            track.lineWidth = line
            NSColor.black.withAlphaComponent(0.25).setStroke()
            track.stroke()
            let arc = NSBezierPath()
            arc.appendArc(withCenter: CGPoint(x: bounds.midX, y: bounds.midY), radius: circle.width / 2, startAngle: 90,
                          endAngle: 90 - 3.6 * CGFloat(max(percent, 3)), clockwise: true)
            arc.lineWidth = line
            arc.lineCapStyle = .round
            let ink = NSColor.black.withAlphaComponent(waits ? 0.45 : 1)
            ink.setStroke()
            arc.stroke()
            let font = NSFont.monospacedDigitSystemFont(ofSize: percent == 100 ? 7 : 9, weight: .bold)
            let text = NSAttributedString(string: String(percent), attributes: [.font: font, .foregroundColor: ink])
            let size = text.size()
            // Digits stand on the base line and reach up to the height of a capital.
            text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - font.capHeight / 2 + font.descender))
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - The panel

    @objc private func toggle() {
        if let popover { return popover.performClose(nil) }
        guard let button = item?.button else { return }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = MenuPanel(dock) { [weak popover] in popover?.performClose(nil) }
        self.popover = popover
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// The panel and its pictures go with it.
    func popoverDidClose(_ notification: Notification) {
        popover?.contentViewController = nil
        popover = nil
    }
}

private extension UserDefaults {
    @objc dynamic var showsStatusItem: Bool { bool(forKey: StatusItem.key) }
}
