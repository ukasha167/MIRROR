import AppKit
import MirrorRenderer
import QuartzCore

/// The toolbar: window buttons, the window's name, and Android's buttons. A bar above the picture, or a
/// sheet of glass behind the whole phone (`isSheet`). It moves the window. `ToolbarReveal` decides when it shows.
///
/// Hidden, it is clear but still there, so that VoiceOver finds its buttons.
final class ToolbarView: NSView {
    /// Tests replace it.
    var reducesMotion: () -> Bool = { MotionSettings.reducesMotion }
    var onWindowButton: (WindowButtons.Kind) -> Void = { _ in }
    var onButton: (NavigationButtons.Button) -> Void = { _ in }
    /// A button took the keyboard, or gave it up.
    var onFocus: (Bool) -> Void = { _ in }
    /// The keyboard goes back to the picture.
    var onLeave: () -> Void = {}

    private(set) var isShown = false
    /// The sheet is this much wider than the phone needs. The buttons stay where they are.
    var drawer: CGFloat = 0 { didSet { if drawer != oldValue { placeEnds() } } }
    private var start: NSLayoutConstraint?, end: NSLayoutConstraint?
    /// It fills the window behind the phone and grows out of it, with the buttons in its top edge.
    var isSheet = false {
        didSet {
            guard isSheet != oldValue else { return }
            corner = ChromeLayout.bar / 2
            rows.forEach { $0.constant = (isSheet ? ChromeEdges.sheet.top : ChromeLayout.bar) / 2 }
        }
    }
    var corner = ChromeLayout.bar / 2 { didSet { if corner != oldValue { setCorner() } } }
    /// Where the middle of the buttons is, from the top.
    private var rows: [NSLayoutConstraint] = []
    private var glass = NSView()
    /// In full screen the toolbar comes from above the picture, otherwise from behind it.
    var comesFromAbove = false

    private(set) lazy var windowButtons = WindowButtons { [weak self] kind in
        self?.leaveIfFocused()
        self?.onWindowButton(kind)
    }
    /// Quick settings get their button here, after App switcher.
    private(set) var phoneButtons: [ChromeButton] = []
    private let kinds: [NavigationButtons.Button]
    /// The buttons and the names, on the glass.
    private let content = NSView()
    private let names = NSStackView()
    let copy = CopyChip()
    private let name = ToolbarView.label(.systemFont(ofSize: 13, weight: .semibold), .labelColor)
    private let note = ToolbarView.label(.systemFont(ofSize: 11), .secondaryLabelColor)

    var title: String {
        get { name.stringValue }
        set { name.stringValue = newValue }
    }

    /// Small text under the title. Empty: none.
    var subtitle: String {
        get { note.stringValue }
        set {
            note.stringValue = newValue
            note.isHidden = newValue.isEmpty
        }
    }

    var controls: [ChromeButton] { windowButtons.buttons + phoneButtons }

    func button(_ kind: NavigationButtons.Button) -> ChromeButton? { zip(kinds, phoneButtons).first { $0.0 == kind }?.1 }

    init(buttons: [NavigationButtons.Button]) {
        kinds = buttons
        super.init(frame: CGRect(x: 0, y: 0, width: 400, height: ChromeLayout.bar))
        phoneButtons = buttons.map { button in
            let view = ChromeButton.symbol(button)
            view.onPress = { [weak self] in
                self?.leaveIfFocused()
                self?.onButton(button)
            }
            return view
        }
        wantsLayer = true
        alphaValue = 0
        subtitle = ""
        fillContent()
        glass = Self.glass(around: content)
        setCorner()
        glass.frame = bounds
        glass.autoresizingMask = [.width, .height]
        addSubview(glass)
        for control in controls {
            control.onFocus = { [weak self] in self?.onFocus($0) }
            control.onKey = { [weak self, weak control] event in
                guard let self, let control else { return false }
                return key(event, on: control)
            }
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel(words("Toolbar"))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: - Parts

    private func fillContent() {
        content.wantsLayer = true
        names.setViews([name, note], in: .leading)
        names.orientation = .vertical
        names.alignment = .leading
        names.spacing = 0
        let actions = NSStackView(views: phoneButtons)
        actions.spacing = 2
        for view in [windowButtons, names, copy, actions] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            rows.append(view.centerYAnchor.constraint(equalTo: content.topAnchor, constant: ChromeLayout.bar / 2))
        }
        NSLayoutConstraint.activate(rows)
        let end = actions.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10)
        let start = windowButtons.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16)
        (self.start, self.end) = (start, end)
        NSLayoutConstraint.activate([
            start, end,
            names.leadingAnchor.constraint(equalTo: windowButtons.trailingAnchor, constant: 12),
            names.trailingAnchor.constraint(lessThanOrEqualTo: actions.leadingAnchor, constant: -8),
            copy.leadingAnchor.constraint(greaterThanOrEqualTo: windowButtons.trailingAnchor, constant: 8),
            copy.trailingAnchor.constraint(equalTo: actions.leadingAnchor, constant: -8),
        ])
    }

    /// The drawer is at the right, whichever end of the toolbar that is.
    private func placeEnds() {
        start?.constant = 16 + (isRightToLeft ? drawer : 0)
        end?.constant = -10 - (isRightToLeft ? 0 : drawer)
    }

    private static func label(_ font: NSFont, _ color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.font = font
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.init(490), for: .horizontal)
        return label
    }

    /// Liquid Glass, or the older blur before macOS 26.
    private static func glass(around content: NSView) -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.contentView = content
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .headerView
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true
        content.frame = blur.bounds
        content.autoresizingMask = [.width, .height]
        blur.addSubview(content)
        return blur
    }

    private func setCorner() {
        if #available(macOS 26.0, *), let glass = glass as? NSGlassEffectView {
            glass.cornerRadius = corner
        } else {
            glass.layer?.cornerRadius = corner
        }
    }

    /// The chip stands beside the buttons, in the place of the notice.
    func showCopy(_ kind: CopyChip.Kind, onEnd: @escaping () -> Void) {
        note.alphaValue = 0
        copy.show(kind, moves: !reducesMotion()) { [weak self] in
            self?.note.alphaValue = 1
            onEnd()
        }
    }

    /// The buttons come first. A name with room for only a letter or two goes.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let actions = CGFloat(phoneButtons.count) * 32 - 2
        names.isHidden = newSize.width - drawer - WindowButtons.size.width - actions - 46 < 44
    }

    // MARK: - Mouse

    /// Hidden, it takes no clicks: in full screen it lies over the picture.
    override func hitTest(_ point: NSPoint) -> NSView? { isShown ? super.hitTest(point) : nil }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        guard event.clickCount == 2 else { return window.performDrag(with: event) }
        // What the user chose for title bars in System Settings.
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "None": break
        case "Minimize": onWindowButton(.minimize)
        default: onWindowButton(.zoom)
        }
    }

    // MARK: - Keyboard

    var hasFocus: Bool { controls.contains { $0 === window?.firstResponder } }

    func focus() { window?.makeFirstResponder(phoneButtons.first ?? windowButtons.buttons[0]) }

    private func leaveIfFocused() { if hasFocus { onLeave() } }

    /// Arrows and Tab move between the buttons, Return presses, Escape leaves. Space is AppKit's.
    private func key(_ event: NSEvent, on control: ChromeButton) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        switch event.keyCode {
        case 123: move(-1, from: control)
        case 124: move(1, from: control)
        case 48: move(event.modifierFlags.contains(.shift) ? -1 : 1, from: control)
        case 36, 76: if !event.isARepeat { control.performClick(nil) }
        case 53: onLeave()
        default: return false
        }
        return true
    }

    private func move(_ step: Int, from control: ChromeButton) {
        guard let index = controls.firstIndex(where: { $0 === control }) else { return }
        window?.makeFirstResponder(controls[(index + step + controls.count) % controls.count])
    }

    // MARK: - Motion

    /// How far the toolbar is from its place, and how clear it is.
    struct Pose: Equatable {
        /// In points. For a sheet: 0 is out, -1 is behind the phone and as small as it.
        var slide: CGFloat
        var opacity: Float
    }

    /// What the user sees now, in the middle of an animation too. Tests replace it.
    lazy var seen: () -> Pose = { [weak self] in
        guard let self else { return Pose(slide: 0, opacity: 0) }
        guard let layer, layer.animation(forKey: "fade") != nil, let now = layer.presentation() else { return pose(isShown) }
        let slide = isSheet ? (now.transform.m11 - 1) * bounds.width / (2 * ChromeEdges.sheet.side)
            : now.value(forKeyPath: "transform.translation.y") as? CGFloat ?? 0
        return Pose(slide: slide, opacity: now.opacity)
    }

    /// The sheet at `slide`, between its own size and the phone's. AppKit's layers grow from their lower left corner.
    private func sheet(at slide: CGFloat) -> CATransform3D {
        let edges = ChromeEdges.sheet
        guard bounds.width > 0, bounds.height > 0 else { return CATransform3DIdentity }
        var transform = CATransform3DMakeTranslation(-slide * edges.side, -slide * edges.bottom, 0)
        transform.m11 = 1 + slide * 2 * edges.side / bounds.width
        transform.m22 = 1 + slide * (edges.top + edges.bottom) / bounds.height
        return transform
    }

    private func pose(_ shown: Bool) -> Pose {
        Pose(slide: shown ? 0 : isSheet ? -1 : comesFromAbove ? ChromeLayout.bar : -ChromeLayout.bar, opacity: shown ? 1 : 0)
    }

    /// Starts from what the user sees, so a change of mind in the middle does not jump.
    func show(_ shown: Bool) {
        guard shown != isShown else { return }
        let (from, to) = (seen(), pose(shown))
        isShown = shown
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        alphaValue = CGFloat(to.opacity)
        layer?.add(Self.spring("opacity", from.opacity, to.opacity), forKey: "fade")
        if reducesMotion() {
            layer?.removeAnimation(forKey: "slide")
        } else if isSheet {
            layer?.add(Self.spring("transform", sheet(at: from.slide), sheet(at: to.slide)), forKey: "slide")
        } else {
            layer?.add(Self.spring("transform.translation.y", from.slide, to.slide), forKey: "slide")
        }
        content.layer?.removeAnimation(forKey: "fade")
        // The glass is half way out before its buttons show.
        if shown, from.opacity < 0.5, !reducesMotion() { content.layer?.add(Self.lateFade(), forKey: "fade") }
        if !shown, isSheet { content.layer?.add(Self.earlyFade(), forKey: "fade") }
        CATransaction.commit()
    }

    /// The buttons go before their glass.
    private static func earlyFade() -> CAAnimation {
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        (fade.values, fade.keyTimes, fade.duration) = ([1, 0, 0], [0, 0.25, 1], 0.4)
        return fade
    }

    private static func lateFade() -> CAAnimation {
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue, fade.duration) = (0, 1, 0.12)
        fade.beginTime = CACurrentMediaTime() + 0.06
        fade.fillMode = .backwards
        return fade
    }

    /// As fast as iPhone Mirroring's, which is out after 0.15 s and gone after 0.2 s, and as even.
    private static func spring(_ key: String, _ from: Any, _ to: Any) -> CAAnimation {
        let spring = CASpringAnimation(perceptualDuration: 0.2, bounce: 0)
        spring.keyPath = key
        spring.fromValue = from
        spring.toValue = to
        spring.duration = spring.settlingDuration
        return spring
    }
}
