import AppKit

/// A piece of Liquid Glass: the dock, the Search pill, a folder, the search field. macOS bends what lies behind it.
/// With Reduce Transparency macOS would paint it grey, and before macOS 26 there is no such glass. Mirror then puts a
/// blurred part of the wallpaper there itself.
final class GlassPanel: NSView {
    /// What stands on the glass.
    let content = NSView()
    var corner: CGFloat = 0 { didSet { if corner != oldValue { shape() } } }
    /// The wallpaper, blurred already. It covers the whole of `scene`.
    var behind: CGImage? { didSet { own.contents = behind } }
    /// The view that the wallpaper fills.
    weak var scene: NSView?
    /// Lighter than its surroundings, or darker.
    var isDark = true { didSet { if isDark != oldValue { shape() } } }

    private var glass: NSView?
    private let own = CALayer(), shade = CALayer()
    /// Tests replace it.
    static var reducesTransparency: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }

    init(clear: Bool = false) {
        super.init(frame: .zero)
        wantsLayer = true
        content.wantsLayer = true
        own.contentsGravity = .resizeAspectFill
        own.masksToBounds = true
        for each in [own, shade] {
            each.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "contentsRect": NSNull(), "hidden": NSNull()]
            layer?.addSublayer(each)
        }
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = clear ? .clear : .regular
            addSubview(glass)
            self.glass = glass
        }
        choose()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(choose), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    var isGlass: Bool { glass?.isHidden == false }

    @objc private func choose() {
        let isGlass = glass != nil && !Self.reducesTransparency()
        glass?.isHidden = !isGlass
        own.isHidden = isGlass
        shade.isHidden = isGlass
        content.removeFromSuperview()
        if isGlass, #available(macOS 26.0, *), let glass = glass as? NSGlassEffectView {
            glass.contentView = content
        } else {
            if #available(macOS 26.0, *) { (glass as? NSGlassEffectView)?.contentView = nil }
            addSubview(content)
        }
        shape()
        needsLayout = true
    }

    private func shape() {
        if #available(macOS 26.0, *) { (glass as? NSGlassEffectView)?.cornerRadius = corner }
        glass?.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        for each in [own, shade] {
            each.cornerRadius = corner
            each.cornerCurve = .continuous
        }
        shade.backgroundColor = isDark ? CGColor(gray: 0.12, alpha: 0.42) : CGColor(gray: 1, alpha: 0.38)
        shade.borderColor = CGColor(gray: 1, alpha: 0.2)
        shade.borderWidth = 0.5
    }

    override func layout() {
        super.layout()
        glass?.frame = bounds
        content.frame = bounds
        for each in [own, shade] { each.frame = bounds }
        guard let scene, scene.bounds.width > 0, scene.bounds.height > 0 else { return }
        let part = convert(bounds, to: scene), whole = scene.bounds
        own.contentsRect = CGRect(x: part.minX / whole.width, y: part.minY / whole.height,
                                  width: part.width / whole.width, height: part.height / whole.height)
    }
}
