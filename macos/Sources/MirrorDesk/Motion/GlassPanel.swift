import AppKit

/// A piece of Liquid Glass: the dock, the Search pill, a folder, the search field. macOS bends what lies behind it.
/// Clear glass, as in the dock of an iPhone: the wallpaper shows through it, a little lighter, and light runs along the edge.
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

    private var glass: NSView?
    private let own = CALayer(), shade = CALayer()
    /// The light on the edge: bright at the top left and the bottom right.
    private let rim = CAGradientLayer(), rimShape = CALayer()
    /// Tests replace it.
    static var reducesTransparency: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        content.wantsLayer = true
        own.contentsGravity = .resizeAspectFill
        own.masksToBounds = true
        rim.colors = [0.85, 0.22, 0.1, 0.22, 0.6].map { CGColor(gray: 1, alpha: $0) }
        rim.locations = [0, 0.3, 0.5, 0.7, 1]
        rim.mask = rimShape
        rim.zPosition = 1
        rimShape.borderColor = .white
        rimShape.borderWidth = 1
        for each in [own, shade, rim, rimShape] {
            each.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "contentsRect": NSNull(), "hidden": NSNull(),
                            "cornerRadius": NSNull(), "startPoint": NSNull(), "endPoint": NSNull()]
        }
        for each in [own, shade, rim] { layer?.addSublayer(each) }
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .clear
            glass.appearance = NSAppearance(named: .aqua)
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
        for each in [own, shade, rimShape] {
            each.cornerRadius = corner
            each.cornerCurve = .continuous
        }
        shade.backgroundColor = CGColor(gray: 1, alpha: 0.24)
    }

    override func layout() {
        super.layout()
        glass?.frame = bounds
        content.frame = bounds
        for each in [own, shade, rim, rimShape] { each.frame = bounds }
        // The light comes from the same side whatever the length of the glass.
        let lean = min(1, bounds.height / max(bounds.width, 1)) / 2
        rim.startPoint = CGPoint(x: 0.5 - lean, y: 1)
        rim.endPoint = CGPoint(x: 0.5 + lean, y: 0)
        guard let scene, scene.bounds.width > 0, scene.bounds.height > 0 else { return }
        let part = convert(bounds, to: scene), whole = scene.bounds
        own.contentsRect = CGRect(x: part.minX / whole.width, y: part.minY / whole.height,
                                  width: part.width / whole.width, height: part.height / whole.height)
    }
}
