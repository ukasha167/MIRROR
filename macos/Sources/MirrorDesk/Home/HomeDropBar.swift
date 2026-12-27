import AppKit
import MirrorRenderer
import QuartzCore

/// What a carried icon can be dropped on.
enum HomeDrop: Equatable {
    case remove, uninstall

    var title: String { self == .remove ? words("Remove") : words("Uninstall") }
    var symbol: String { self == .remove ? "minus.circle" : "trash" }
}

/// Glass buttons in the place of the clock while the hand carries an icon, as "Edit" and "Done" on an iPhone.
/// They take no mouse events: `HomeView` asks which one is under the hand.
final class HomeDropBar: NSView {
    private(set) var drops: [HomeDrop] = []
    /// Under the hand. It grows and gets its colour.
    private(set) var aimed: HomeDrop?
    private var pills: [(drop: HomeDrop, view: HomeDropPill)] = []
    /// Dark letters, on a light wallpaper.
    var isOnLight = false { didSet { pills.forEach { $0.view.isOnLight = isOnLight } } }
    var glass: [GlassPanel] { all.map(\.glass) }
    private let all: [HomeDropPill]
    var reducesMotion: () -> Bool = { MotionSettings.reducesMotion } { didSet { all.forEach { $0.reducesMotion = reducesMotion } } }

    init() {
        let both = [HomeDrop.remove, .uninstall]
        all = both.map { HomeDropPill($0) }
        pills = Array(zip(both, all))
        super.init(frame: .zero)
        wantsLayer = true
        for pill in all {
            pill.alphaValue = 0
            addSubview(pill)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ drops: [HomeDrop], zoom: CGFloat, moves: Bool) {
        let old = self.drops
        self.drops = drops
        aim(drops.contains { $0 == aimed } ? aimed : nil)
        let gap = (10 * zoom).rounded(), shown = pills.filter { drops.contains($0.drop) }
        let sizes = shown.map { $0.view.size(at: zoom) }
        var x = ((bounds.width - sizes.map(\.width).reduce(0, +) - gap * CGFloat(max(0, sizes.count - 1))) / 2).rounded()
        for (pill, size) in zip(shown, sizes) {
            pill.view.set(zoom: zoom)
            let frame = CGRect(x: x, y: bounds.height - (11 * zoom).rounded() - size.height, width: size.width, height: size.height)
            // One that was there makes room for the other.
            if moves, old.contains(pill.drop) { slide(pill.view, to: frame) } else { pill.view.frame = frame }
            x += size.width + gap
        }
        for pill in pills {
            let alpha: CGFloat = drops.contains(pill.drop) ? 1 : 0
            guard pill.view.alphaValue != alpha else { continue }
            guard moves else { pill.view.alphaValue = alpha; continue }
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.2
                pill.view.animator().alphaValue = alpha
            }
            if alpha == 1 { pill.view.grow(from: 0.8, to: 1) }
        }
    }

    private func slide(_ view: NSView, to frame: CGRect) {
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.25
            $0.timingFunction = CAMediaTimingFunction(name: .easeOut)
            view.animator().frame = frame
        }
    }

    func aim(_ drop: HomeDrop?) {
        guard drop != aimed else { return }
        aimed = drop
        for pill in pills { pill.view.isAimed = pill.drop == drop }
    }

    /// A hand near a button means it, up to the edge of the window.
    func drop(at point: CGPoint, zoom: CGFloat) -> HomeDrop? {
        let room = 8 * zoom
        return pills.first { pill in
            guard drops.contains(pill.drop) else { return false }
            let frame = pill.view.frame
            return point.x > frame.minX - room && point.x < frame.maxX + room && point.y > frame.minY - room
        }?.drop
    }

    /// The middle of a button.
    func middle(of drop: HomeDrop) -> CGPoint? {
        pills.first { $0.drop == drop && drops.contains(drop) }.map { CGPoint(x: $0.view.frame.midX, y: $0.view.frame.midY) }
    }
}

private final class HomeDropPill: NSView {
    let glass = GlassPanel()
    private let drop: HomeDrop
    private let fill = CALayer(), icon = NSImageView(), label: NSTextField
    private var zoom: CGFloat = 1
    var reducesMotion: () -> Bool = { MotionSettings.reducesMotion }
    var isOnLight = false { didSet { glass.isOnLight = isOnLight; paint() } }
    var isAimed = false {
        didSet {
            guard isAimed != oldValue else { return }
            paint()
            grow(from: isAimed ? 1 : 1.1, to: isAimed ? 1.1 : 1)
        }
    }

    init(_ drop: HomeDrop) {
        self.drop = drop
        label = NSTextField(labelWithString: drop.title)
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(glass)
        glass.content.layer?.addSublayer(fill)
        fill.opacity = 0
        fill.backgroundColor = drop == .uninstall ? CGColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 0.92) : CGColor(gray: 1, alpha: 0.88)
        icon.image = NSImage(systemSymbolName: drop.symbol, accessibilityDescription: nil)
        for view in [icon, label] as [NSView] { glass.content.addSubview(view) }
        set(zoom: 1)
        paint()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func set(zoom: CGFloat) {
        self.zoom = zoom
        glass.zoom = zoom
        label.font = .systemFont(ofSize: max(10, 15 * zoom), weight: .semibold)
        icon.symbolConfiguration = .init(pointSize: max(9, 14 * zoom), weight: .semibold)
        needsLayout = true
    }

    func size(at zoom: CGFloat) -> CGSize {
        set(zoom: zoom)
        return CGSize(width: (icon.fittingSize.width + label.fittingSize.width + 35 * zoom).rounded(), height: (40 * zoom).rounded())
    }

    private func paint() {
        let ink: NSColor = isAimed ? (drop == .uninstall ? .white : .black) : isOnLight ? NSColor(white: 0.1, alpha: 1) : .white
        label.textColor = ink
        icon.contentTintColor = drop == .uninstall && !isAimed ? NSColor(srgbRed: 1, green: isOnLight ? 0.2 : 0.42, blue: isOnLight ? 0.16 : 0.38, alpha: 1) : ink
        fill.opacity = isAimed ? 1 : 0
    }

    /// AppKit's layers grow from their lower left corner.
    func grow(from old: CGFloat, to new: CGFloat) {
        func scaled(_ scale: CGFloat) -> CATransform3D {
            CATransform3DScale(CATransform3DMakeTranslation(bounds.width * (1 - scale) / 2, bounds.height * (1 - scale) / 2, 0), scale, scale, 1)
        }
        let spring = CASpringAnimation(perceptualDuration: 0.28, bounce: 0.2)
        spring.keyPath = "transform"
        (spring.fromValue, spring.toValue) = (scaled(old), scaled(new))
        glass.layer?.transform = scaled(new)
        if !reducesMotion() { glass.layer?.add(spring, forKey: "grow") }
    }

    override func layout() {
        super.layout()
        // A frame counts only without the transform.
        let grown = glass.layer?.transform ?? CATransform3DIdentity
        glass.layer?.transform = CATransform3DIdentity
        glass.frame = bounds
        glass.corner = bounds.height / 2
        glass.layoutSubtreeIfNeeded()
        glass.layer?.transform = grown
        fill.frame = bounds
        fill.cornerRadius = bounds.height / 2
        let (picture, text) = (icon.fittingSize, label.fittingSize)
        let start = ((bounds.width - picture.width - text.width - 5 * zoom) / 2).rounded()
        icon.frame = turned(CGRect(x: start, y: ((bounds.height - picture.height) / 2).rounded(), width: picture.width, height: picture.height))
        label.frame = turned(CGRect(x: start + picture.width + 5 * zoom, y: ((bounds.height - text.height) / 2).rounded(), width: text.width, height: text.height))
    }
}
