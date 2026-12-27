import AppKit
import MirrorRenderer

/// A piece of Liquid Glass: the dock, the Search pill, a folder, the search field. `GlassLens` makes its picture from the
/// wallpaper. Apple's own glass follows the tint that the user chose for macOS, up to nearly no glass at all.
/// With Reduce Transparency, or without Metal, a blurred part of the wallpaper stands there.
final class GlassPanel: NSView {
    /// What stands on the glass.
    let content = NSView()
    var corner: CGFloat = 0 { didSet { if corner != oldValue { shape() } } }
    /// How much of a phone's full size the window shows.
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { needsLayout = true } } }
    /// What stands on it is dark.
    var isOnLight = false { didSet { if isOnLight != oldValue { shape() } } }
    /// The view that the wallpaper fills.
    weak var scene: NSView?

    /// What lies behind, and the blurred wallpaper. Both cover the whole of `scene`.
    private var behind: CGImage?, blurred: CGImage?
    private let dim: CGFloat
    private let own = CALayer(), shade = CALayer()
    private var shown: GlassLens.Piece?
    /// Tests replace it.
    static var reducesTransparency: () -> Bool = { MotionSettings.reducesTransparency || Contrast.isIncreased() }

    /// `dim`: how dark Home is behind it.
    init(dim: CGFloat = 0) {
        self.dim = dim
        super.init(frame: .zero)
        wantsLayer = true
        content.wantsLayer = true
        for each in [own, shade] {
            each.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "contentsRect": NSNull(), "hidden": NSNull(), "cornerRadius": NSNull()]
            each.cornerCurve = .continuous
            each.masksToBounds = true
            layer?.addSublayer(each)
        }
        shade.backgroundColor = CGColor(gray: 1, alpha: 0.24)
        addSubview(content)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(shape), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(shape), name: MotionSettings.didChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private(set) var isGlass = false

    func show(_ behind: CGImage?, blurred: CGImage?) {
        (self.behind, self.blurred) = (behind, blurred)
        shape()
    }

    @objc private func shape() {
        shown = nil
        needsLayout = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        content.frame = bounds
        for each in [own, shade] { each.frame = bounds }
        guard let scene, scene.bounds.width > 0, scene.bounds.height > 0, bounds.width > 1, bounds.height > 1 else { return }
        let part = convert(bounds, to: scene), whole = scene.bounds
        let top = scene.isFlipped ? part.minY : whole.height - part.maxY
        let piece = GlassLens.Piece(frame: CGRect(x: part.minX, y: top, width: part.width, height: part.height), scene: whole.size,
                                    corner: corner, scale: window?.backingScaleFactor ?? 2, zoom: zoom, dim: dim)
        // Increase Contrast: a line around it, and a dark or light ground that hides the wallpaper.
        let isStrong = Contrast.isIncreased()
        shade.backgroundColor = isStrong ? CGColor(gray: isOnLight ? 1 : 0, alpha: 0.72) : CGColor(gray: 1, alpha: 0.24)
        (shade.borderWidth, shade.borderColor) = (isStrong ? 1.5 : 0, CGColor(gray: isOnLight ? 0 : 1, alpha: 0.9))
        guard piece != shown else { return }
        shown = piece
        let picture = Self.reducesTransparency() ? nil : behind.flatMap { GlassLens.shared?.picture(of: piece, before: $0) }
        isGlass = picture != nil
        shade.isHidden = isGlass
        own.contents = picture ?? blurred
        // The picture of the glass has its shape already.
        for each in [own, shade] { each.cornerRadius = isGlass ? 0 : corner }
        own.contentsGravity = isGlass ? .resize : .resizeAspectFill
        own.contentsRect = isGlass ? CGRect(x: 0, y: 0, width: 1, height: 1) : CGRect(
            x: part.minX / whole.width, y: part.minY / whole.height, width: part.width / whole.width, height: part.height / whole.height)
    }
}
