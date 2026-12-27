import AppKit
import QuartzCore

/// A question over Home, as an iPhone asks it: a card of glass with two buttons. It takes every click until it is answered.
/// Return alone does nothing, so nobody loses an app by a key: Tab or an arrow chooses a button first.
final class HomeAlertView: NSView {
    let panel = GlassPanel(dim: 0.42)
    private let title: NSTextField, message: NSTextField
    let cancel: HomeAlertButton, confirm: HomeAlertButton
    private let onEnd: () -> Void
    private var isDone = false
    var zoom: CGFloat = 1 { didSet { needsLayout = true } }

    /// `onEnd`: after either answer.
    init(title: String, message: String, action: String, onConfirm: @escaping () -> Void, onEnd: @escaping () -> Void) {
        self.title = NSTextField(wrappingLabelWithString: title)
        self.message = NSTextField(wrappingLabelWithString: message)
        cancel = HomeAlertButton(words("Cancel"), CGColor(gray: 1, alpha: 0.2))
        confirm = HomeAlertButton(action, CGColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 1))
        self.onEnd = onEnd
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = CGColor(gray: 0, alpha: 0.42)
        addSubview(panel)
        for text in [self.title, self.message] {
            text.textColor = .white
            text.alignment = .center
            text.isSelectable = false
        }
        for view in [self.title, self.message, cancel, confirm] as [NSView] { panel.content.addSubview(view) }
        cancel.onPress = { [weak self] in self?.end() }
        confirm.onPress = { [weak self] in
            guard let self, !isDone else { return }
            end()
            onConfirm()
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(title)
        setAccessibilityModal(true)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override var acceptsFirstResponder: Bool { true }

    func end() {
        guard !isDone else { return }
        isDone = true
        onEnd()
    }

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 53: end()
        case 48: choose(chosen === cancel ? confirm : cancel)
        case 123: choose(cancel)
        case 124: choose(confirm)
        case 36, 76, 49: if !event.isARepeat { chosen?.onPress() }
        default: break
        }
    }

    /// With the keyboard. Nil: none yet.
    private(set) var chosen: HomeAlertButton?

    private func choose(_ button: HomeAlertButton) {
        chosen = button
        for each in [cancel, confirm] { each.isChosen = each === button }
        announce(button.title)
    }

    override func accessibilityPerformCancel() -> Bool {
        end()
        return true
    }
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}

    /// It comes a little too large and settles.
    func appear() {
        guard let layer = panel.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.duration) = (0, 0.18)
        self.layer?.add(fade, forKey: "fade")
        let scale: CGFloat = 1.14, spring = CASpringAnimation(perceptualDuration: 0.34, bounce: 0.1)
        spring.keyPath = "transform"
        let size = panel.bounds.size
        spring.fromValue = CATransform3DScale(CATransform3DMakeTranslation(size.width * (1 - scale) / 2, size.height * (1 - scale) / 2, 0), scale, scale, 1)
        layer.add(spring, forKey: "come")
    }

    override func layout() {
        super.layout()
        let edge = (18 * zoom).rounded(), width = min(bounds.width - 2 * edge, (300 * zoom).rounded()), inside = width - 2 * edge
        title.font = .systemFont(ofSize: max(12, 17 * zoom), weight: .semibold)
        message.font = .systemFont(ofSize: max(10, 14 * zoom))
        func height(_ text: NSTextField) -> CGFloat { text.sizeThatFits(NSSize(width: inside, height: 1000)).height.rounded(.up) }
        let (top, low, button) = (height(title), height(message), (46 * zoom).rounded())
        let whole = edge + button + edge + low + (6 * zoom).rounded() + top + (22 * zoom).rounded()
        panel.zoom = zoom
        panel.corner = (34 * zoom).rounded()
        panel.frame = CGRect(x: ((bounds.width - width) / 2).rounded(), y: ((bounds.height - whole) / 2).rounded(), width: width, height: whole)
        let gap = (10 * zoom).rounded(), half = ((inside - gap) / 2).rounded()
        cancel.frame = turned(CGRect(x: edge, y: edge, width: half, height: button), in: width)
        confirm.frame = turned(CGRect(x: edge + half + gap, y: edge, width: inside - half - gap, height: button), in: width)
        for each in [cancel, confirm] { each.zoom = zoom }
        message.frame = CGRect(x: edge, y: edge + button + edge, width: inside, height: low)
        title.frame = CGRect(x: edge, y: message.frame.maxY + (6 * zoom).rounded(), width: inside, height: top)
    }
}

final class HomeAlertButton: NSView {
    var onPress: () -> Void = {}
    var zoom: CGFloat = 1 { didSet { needsLayout = true } }
    private let label: NSTextField
    var title: String { label.stringValue }
    var isChosen = false {
        didSet {
            layer?.borderWidth = isChosen ? 3 : 0
            layer?.borderColor = .white
        }
    }

    init(_ title: String, _ colour: CGColor) {
        label = NSTextField(labelWithString: title)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = colour
        label.textColor = .white
        label.alignment = .center
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func accessibilityPerformPress() -> Bool {
        onPress()
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseDown(with event: NSEvent) { alphaValue = 0.6 }
    override func mouseUp(with event: NSEvent) {
        alphaValue = 1
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress() }
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
        label.font = .systemFont(ofSize: max(11, 16 * zoom), weight: .medium)
        let height = label.fittingSize.height
        label.frame = CGRect(x: 4, y: ((bounds.height - height) / 2).rounded(), width: bounds.width - 8, height: height)
    }
}
