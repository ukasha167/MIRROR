import AppKit
import MirrorRenderer
import UniformTypeIdentifiers

/// A banner of glass at the lower edge of the picture, for a few seconds: a file that is on the phone now, with Open, Share
/// and a button that closes it, or what went wrong. A click beside the buttons shows the file's folder.
final class SavedChip: NSView {
    enum Choice: Equatable { case open, share, folder }

    private static let time = 6.0
    private static let corner: CGFloat = 26

    private let icon = NSImageView()
    private let title = SavedChip.label(.systemFont(ofSize: 13, weight: .semibold), .labelColor)
    private let detail = SavedChip.label(.systemFont(ofSize: 11), .secondaryLabelColor)
    private let buttons = NSStackView()
    private(set) lazy var closeButton = makeClose()
    private var onChoice: ((Choice) -> Void)?
    private var hiding: DispatchWorkItem?
    private var isHovered = false
    private(set) var isShown = false
    /// Tests replace it.
    var reducesMotion: () -> Bool = { MotionSettings.reducesMotion }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        alphaValue = 0
        isHidden = true
        translatesAutoresizingMaskIntoConstraints = false
        title.lineBreakMode = .byTruncatingMiddle
        buttons.setViews([button(words("Open"), #selector(open)), button(words("Share"), #selector(share))], in: .leading)
        buttons.spacing = 4
        let texts = NSStackView(views: [title, detail])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 1
        let row = NSStackView(views: [icon, texts, buttons, closeButton])
        row.spacing = 10
        row.setCustomSpacing(8, after: buttons)
        row.edgeInsets = NSEdgeInsets(top: 9, left: 14, bottom: 9, right: 12)
        row.translatesAutoresizingMaskIntoConstraints = false
        let glass = Self.glass(around: row)
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor), glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor), glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 2 * Self.corner),
            // A row centres its parts and lets a tall one reach the edges.
            texts.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: 10),
            texts.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -10),
            icon.widthAnchor.constraint(equalToConstant: 30), icon.heightAnchor.constraint(equalToConstant: 30),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: - Parts

    private static func label(_ font: NSFont, _ color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        (label.font, label.textColor) = (font, color)
        label.setContentCompressionResistancePriority(.init(400), for: .horizontal)
        return label
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .accessoryBarAction
        button.controlSize = .regular
        button.makeCapsule()
        return button
    }

    /// The grey round one that macOS has in search fields and banners.
    private func makeClose() -> ChromeButton {
        let button = ChromeButton(label: words("Close"))
        button.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 17, weight: .regular).applying(.init(hierarchicalColor: .secondaryLabelColor)))
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.toolTip = words("Close")
        button.onPress = { [weak self] in self?.hide() }
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 24), button.heightAnchor.constraint(equalToConstant: 24)])
        return button
    }

    private static func glass(around content: NSView) -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.contentView = content
            glass.cornerRadius = corner
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .hudWindow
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

    // MARK: - Showing

    /// What VoiceOver reads.
    private(set) var text = ""

    /// `name` in the phone's Download folder. `onChoice` nil: nothing here can reach it on the phone, so there are no buttons.
    func show(file name: String, type: UTType, onChoice: ((Choice) -> Void)?, canOpen: Bool = true) {
        icon.image = NSWorkspace.shared.icon(for: type)
        icon.contentTintColor = nil
        title.stringValue = name
        title.isHidden = false
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        detail.maximumNumberOfLines = 1
        detail.lineBreakMode = .byTruncatingTail
        detail.preferredMaxLayoutWidth = 0
        detail.stringValue = words("In Download")
        show(words("\(DeskController.short(name)) is in Download"), onChoice, canOpen: canOpen)
        let folder = NSAccessibilityCustomAction(name: words("Show in Download")) { [weak self] in
            self?.choose(.folder)
            return true
        }
        setAccessibilityCustomActions(onChoice == nil ? [] : [folder])
        toolTip = onChoice == nil ? nil : words("Show in Download")
    }

    /// What went wrong, which has to be read whole.
    func show(problem text: String) {
        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 18, weight: .medium))
        icon.contentTintColor = .systemYellow
        title.isHidden = true
        detail.font = .systemFont(ofSize: 12, weight: .medium)
        detail.textColor = .labelColor
        detail.maximumNumberOfLines = 5
        detail.lineBreakMode = .byWordWrapping
        // The margins, the picture, the closing button and the spaces between them.
        detail.preferredMaxLayoutWidth = max(120, (superview?.bounds.width ?? 360) - 24 - 100)
        detail.stringValue = text
        setAccessibilityCustomActions([])
        toolTip = nil
        show(text, nil, canOpen: false)
    }

    private func show(_ text: String, _ onChoice: ((Choice) -> Void)?, canOpen: Bool) {
        self.text = text
        self.onChoice = onChoice
        setAccessibilityLabel(text)
        buttons.isHidden = onChoice == nil || !canOpen
        isHidden = false
        isShown = true
        superview?.layoutSubtreeIfNeeded()
        fade(to: 1)
        announce(text)
        hideLater()
    }

    /// It stays while the pointer is on it, as macOS's banners do.
    private func hideLater() {
        hiding?.cancel()
        hiding = nil
        guard !isHovered else { return }
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hiding = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.time, execute: work)
    }

    func hide() {
        hiding?.cancel()
        hiding = nil
        isShown = false
        isHovered = false
        fade(to: 0)
    }

    private func fade(to alpha: CGFloat) {
        if alpha > alphaValue, !reducesMotion(), let layer {
            let spring = CASpringAnimation(perceptualDuration: 0.45, bounce: 0.2)
            spring.keyPath = "transform.translation.y"
            // Up from the lower edge.
            (spring.fromValue, spring.toValue, spring.duration) = (-(bounds.height + 28), 0, spring.settlingDuration)
            layer.add(spring, forKey: "rise")
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            animator().alphaValue = alpha
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { if self?.isShown == false { self?.isHidden = true } }
        }
    }

    // MARK: - Mouse

    /// Beside the buttons the whole banner is one target.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isShown, let hit = super.hitTest(point) else { return nil }
        return hit is NSButton ? hit : self
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if onChoice != nil, bounds.contains(convert(event.locationInWindow, from: nil)) { choose(.folder) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }

    private func hover(_ isOver: Bool) {
        guard isShown else { return }
        isHovered = isOver
        hideLater()
    }

    @objc private func open() { choose(.open) }
    @objc private func share() { choose(.share) }

    private func choose(_ choice: Choice) {
        guard isShown else { return }
        onChoice?(choice)
        hide()
    }
}
