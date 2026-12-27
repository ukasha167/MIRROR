import AppKit
import MirrorRenderer

/// "photo.jpg is in Download", with Open and Share, at the lower edge of the picture for a few seconds.
final class SavedChip: NSView {
    private static let time = 6.0

    private let label = NSTextField(labelWithString: "")
    private let buttons = NSStackView()
    private var onChoice: (Bool) -> Void = { _ in }
    private var hiding: DispatchWorkItem?
    /// Tests replace it.
    var reducesMotion: () -> Bool = { MotionSettings.reducesMotion }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        alphaValue = 0
        isHidden = true
        translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.init(400), for: .horizontal)
        buttons.setViews([button(words("Open"), #selector(open)), button(words("Share"), #selector(share))], in: .leading)
        buttons.spacing = 4
        let row = NSStackView(views: [label, buttons])
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 6, left: 16, bottom: 6, right: 8)
        row.translatesAutoresizingMaskIntoConstraints = false
        let glass = Self.glass(around: row)
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor), glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor), glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 40),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .accessoryBarAction
        button.controlSize = .regular
        return button
    }

    private static func glass(around content: NSView) -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.contentView = content
            glass.cornerRadius = 20
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .hudWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = 20
        blur.layer?.masksToBounds = true
        blur.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: blur.leadingAnchor), content.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
            content.topAnchor.constraint(equalTo: blur.topAnchor), content.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
        ])
        return blur
    }

    var text: String { label.stringValue }

    /// `onChoice` gets false for Open and true for Share. Nil: nothing can open it, so there are no buttons.
    func show(_ text: String, onChoice: ((Bool) -> Void)?) {
        label.stringValue = text
        self.onChoice = onChoice ?? { _ in }
        buttons.isHidden = onChoice == nil
        // Without buttons it may be a longer text about what went wrong, which has to be read whole.
        label.lineBreakMode = onChoice == nil ? .byWordWrapping : .byTruncatingMiddle
        label.maximumNumberOfLines = onChoice == nil ? 4 : 1
        label.preferredMaxLayoutWidth = onChoice == nil ? max(120, (superview?.bounds.width ?? 360) - 24 - 24) : 0
        isHidden = false
        superview?.layoutSubtreeIfNeeded()
        fade(to: 1)
        announce(text)
        hiding?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hiding = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.time, execute: work)
    }

    func hide() {
        hiding?.cancel()
        hiding = nil
        fade(to: 0)
    }

    private func fade(to alpha: CGFloat) {
        if alpha > alphaValue, !reducesMotion(), let layer {
            let spring = CASpringAnimation(perceptualDuration: 0.35, bounce: 0.2)
            spring.keyPath = "transform.translation.y"
            // Up from the lower edge.
            (spring.fromValue, spring.toValue, spring.duration) = (-24, 0, spring.settlingDuration)
            layer.add(spring, forKey: "rise")
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            animator().alphaValue = alpha
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { if self?.alphaValue == 0 { self?.isHidden = true } }
        }
    }

    @objc private func open() { choose(false) }
    @objc private func share() { choose(true) }

    private func choose(_ shares: Bool) {
        onChoice(shares)
        hide()
    }
}
