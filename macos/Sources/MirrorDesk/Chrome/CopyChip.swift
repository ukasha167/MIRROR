import AppKit
import QuartzCore

/// "Text copied" in the toolbar for a moment, when a copy on one side reached the other. It names only the kind: what
/// was copied may be a secret.
final class CopyChip: NSView {
    enum Kind: Equatable {
        case text, link, picture, file, files(Int)

        var symbol: String {
            switch self {
            case .text: "text.alignleft"
            case .link: "link"
            case .picture: "photo"
            case .file, .files: "doc"
            }
        }

        var title: String {
            switch self {
            case .text: words("Text copied")
            case .link: words("Link copied")
            case .picture: words("Picture copied")
            case .file: words("File copied")
            case .files(let count): words("\(count) files copied")
            }
        }
    }

    static let time = 1.2
    private let icon = NSImageView(), label = NSTextField(labelWithString: "")
    private var hiding: DispatchWorkItem?
    private(set) var isShown = false
    var text: String { label.stringValue }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        alphaValue = 0
        translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.init(400), for: .horizontal)
        icon.symbolConfiguration = .init(pointSize: 10, weight: .semibold)
        let row = NSStackView(views: [icon, label])
        row.spacing = 4
        row.edgeInsets = NSEdgeInsets(top: 0, left: 9, bottom: 0, right: 10)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.centerYAnchor.constraint(equalTo: centerYAnchor), heightAnchor.constraint(equalToConstant: 22),
        ])
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
        layer?.cornerRadius = 11
    }

    /// `onEnd`: it is about to go.
    func show(_ kind: Kind, moves: Bool, onEnd: @escaping () -> Void) {
        label.stringValue = kind.title
        icon.image = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil)
        isShown = true
        alphaValue = 1
        superview?.layoutSubtreeIfNeeded()
        announce(kind.title)
        if let layer {
            let fade = CABasicAnimation(keyPath: "opacity")
            (fade.fromValue, fade.toValue, fade.duration) = (0, 1, 0.15)
            layer.add(fade, forKey: "fade")
            if moves { layer.add(shrink(), forKey: "size") }
        }
        hiding?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.hide()
            onEnd()
        }
        hiding = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.time, execute: work)
    }

    private func hide() {
        isShown = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            animator().alphaValue = 0
        }
    }

    /// From the size of what was copied to its own, around its middle.
    private func shrink() -> CAAnimation {
        let scale: CGFloat = 1.7, size = bounds.size
        let spring = CASpringAnimation(perceptualDuration: 0.35, bounce: 0.2)
        spring.keyPath = "transform"
        spring.fromValue = CATransform3DScale(CATransform3DMakeTranslation(size.width * (1 - scale) / 2, size.height * (1 - scale) / 2, 0), scale, scale, 1)
        spring.toValue = CATransform3DIdentity
        spring.duration = spring.settlingDuration
        return spring
    }
}
