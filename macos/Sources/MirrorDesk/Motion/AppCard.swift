import AppKit
import QuartzCore

/// What Mirror can draw of an app before the phone sends its picture.
struct AppLook {
    var package = ""
    var name = ""
    /// A full square. `iconCorner` cuts it.
    var icon: CGImage?
    /// The radius of an icon's corners as a part of its side. 0.5 is a circle.
    var iconCorner: CGFloat = 0.5
    /// The colour that Android shows while the app starts.
    var start: CGColor?
    /// The app as it was last seen in this session.
    var last: CGImage?
}

/// An app as a card: the one thing that is on screen from the icon to the full window, under a hand on the bar and in
/// the App Switcher. It is drawn at the size of the whole picture and scaled, so the app keeps its shape. A lower card
/// shows less of the bottom.
@MainActor
final class AppCard {
    let layer = CALayer()
    /// The phone's live picture, while the card has it.
    let live = CALayer()
    private let clip = CALayer(), app = CALayer(), still = CALayer()
    private let startIcon = CALayer(), icon = CALayer(), shade = CALayer(), shadow = CALayer()
    private(set) var look: AppLook
    private(set) var full: CGSize
    private(set) var place: CardPlace
    /// The decoder must not use the picture again while it is on screen.
    private var held: AnyObject?

    /// Android's own size for it, in dp.
    private static let startIconSide: CGFloat = 108

    init(_ look: AppLook, full: CGSize, zoom: CGFloat, at place: CardPlace) {
        (self.look, self.full, self.place) = (look, full, place)
        for part in [layer, live, clip, app, still, startIcon, icon, shade, shadow] {
            part.actions = Dictionary(uniqueKeysWithValues: [
                "bounds", "position", "contents", "opacity", "transform", "cornerRadius", "hidden", "backgroundColor", "shadowPath", "shadowOpacity",
            ].map { ($0, NSNull()) })
        }
        clip.masksToBounds = true
        clip.cornerCurve = .continuous
        shade.backgroundColor = .black
        shade.opacity = 0
        icon.opacity = 0
        icon.contentsGravity = .resizeAspectFill
        icon.minificationFilter = .trilinear
        still.contentsGravity = .resizeAspectFill
        still.masksToBounds = true
        live.contentsGravity = .resize
        live.isHidden = true
        startIcon.masksToBounds = true
        startIcon.minificationFilter = .trilinear
        shadow.shadowRadius = 26
        shadow.shadowOffset = CGSize(width: 0, height: -8)
        shadow.shadowOpacity = 0
        for part in [startIcon, still, live] { app.addSublayer(part) }
        for part in [app, icon, shade] { clip.addSublayer(part) }
        for part in [shadow, clip] { layer.addSublayer(part) }
        resize(full, zoom: zoom)
        show(look)
        move(to: place)
    }

    func resize(_ full: CGSize, zoom: CGFloat) {
        self.full = full
        let whole = CGRect(origin: .zero, size: full)
        app.bounds = whole
        app.anchorPoint = CGPoint(x: 0, y: 1)
        for part in [still, live] { part.frame = whole }
        let side = min(Self.startIconSide * zoom, full.width * 0.5)
        startIcon.frame = CGRect(x: (full.width - side) / 2, y: (full.height - side) / 2, width: side, height: side)
        move(to: place)
    }

    func show(_ look: AppLook) {
        self.look = look
        app.backgroundColor = look.start ?? CGColor(gray: 0.1, alpha: 1)
        icon.contents = look.icon
        icon.backgroundColor = look.icon == nil ? app.backgroundColor : nil
        startIcon.contents = look.icon
        startIcon.cornerRadius = startIcon.bounds.width * look.iconCorner
        if held == nil { still.contents = look.last }
    }

    /// A picture that came from the phone just now. `owner` lives as long as it is shown.
    func show(picture: Any, owner: AnyObject) {
        still.contents = picture
        held = owner
    }

    /// The live picture takes the place of the still one.
    func goLive(fade time: Double) {
        guard live.isHidden else { return }
        live.isHidden = false
        guard time > 0 else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue, fade.duration) = (0, 1, time)
        live.add(fade, forKey: "live")
    }

    var isLive: Bool { !live.isHidden }
    var hasPicture: Bool { still.contents != nil }

    /// The start of an app as a picture. One from the phone is not in it: `render` knows no such surface.
    func drawing() -> CGImage? {
        guard full.width >= 1, full.height >= 1, let context = CGContext(
            data: nil, width: Int(full.width), height: Int(full.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        app.render(in: context)
        return context.makeImage()
    }

    // MARK: - Where it is

    func move(to place: CardPlace) {
        self.place = place
        let scale = max(place.rect.width / max(full.width, 1), 0.001)
        let size = CGSize(width: full.width, height: place.rect.height / scale)
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.position = CGPoint(x: place.rect.midX, y: place.rect.midY)
        layer.transform = CATransform3DMakeScale(scale, scale, 1)
        clip.frame = CGRect(origin: .zero, size: size)
        clip.cornerRadius = min(place.corner / scale, min(size.width, size.height) / 2)
        app.position = CGPoint(x: 0, y: size.height)
        shade.frame = clip.bounds
        // It fills the card, whatever its shape is on the way.
        let side = max(size.width, size.height)
        icon.frame = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
        if shadow.shadowOpacity > 0 { placeShadow() }
    }

    /// 1: only the icon. 0: only the app.
    var iconShare: CGFloat = 0 { didSet { icon.opacity = Float(iconShare) } }
    var alpha: CGFloat = 1 { didSet { layer.opacity = Float(alpha) } }
    /// Cards further back are darker.
    var dim: CGFloat = 0 { didSet { shade.opacity = Float(dim) } }

    /// Only for a card that keeps its shape: a new path in each frame is not free.
    var hasShadow = false {
        didSet {
            guard hasShadow != oldValue else { return }
            shadow.shadowOpacity = hasShadow ? 0.4 : 0
            placeShadow()
        }
    }

    private func placeShadow() {
        shadow.frame = clip.frame
        shadow.shadowPath = CGPath(roundedRect: clip.bounds, cornerWidth: clip.cornerRadius, cornerHeight: clip.cornerRadius, transform: nil)
    }
}
