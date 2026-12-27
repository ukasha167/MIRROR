import AppKit
import QuartzCore

/// One place on Home, in a folder or in the app list: an icon or a small folder, and its name. Layers only.
@MainActor
final class HomeCell {
    struct Style: Equatable {
        var size: CGSize
        var icon: CGFloat
        var zoom: CGFloat
        var scale: CGFloat
        var showsName = true
        /// Dark letters, on a light wallpaper.
        var isOnLight = false
    }

    private(set) var item: HomeItem
    let layer = CALayer()
    private let body = CALayer(), picture = CALayer(), press = CALayer(), badge = CALayer(), title = CATextLayer()
    private var tiles: [CALayer] = []
    private(set) var style: Style?
    /// A folder shows this many icons.
    static let tileCount = 9

    init(_ item: HomeItem) {
        self.item = item
        for part in [layer, body, picture, press, badge, title] { Self.still(part) }
        press.backgroundColor = .black
        press.opacity = 0
        badge.backgroundColor = CGColor(srgbRed: 0.16, green: 0.42, blue: 0.95, alpha: 1)
        badge.borderColor = .white
        badge.borderWidth = 1.5
        title.alignmentMode = .center
        title.truncationMode = .end
        title.shadowRadius = 2
        title.shadowOffset = CGSize(width: 0, height: -0.5)
        for part in [picture, press, badge] { body.addSublayer(part) }
        for part in [body, title] { layer.addSublayer(part) }
    }

    private static func still(_ layer: CALayer) {
        layer.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "hidden": NSNull(), "opacity": NSNull()]
    }

    /// In the cell's own coordinates.
    var iconFrame: CGRect { body.frame }

    func show(_ item: HomeItem, _ style: Style, catalog: HomeCatalog, art: HomeIconArt) {
        (self.item, self.style) = (item, style)
        layer.bounds = CGRect(origin: .zero, size: style.size)
        let names: CGFloat = style.showsName ? (18 * style.zoom).rounded() : 0
        let x = ((style.size.width - style.icon) / 2).rounded(), y = ((style.size.height - style.icon - names) / 2).rounded() + names
        body.frame = CGRect(x: x, y: y, width: style.icon, height: style.icon)
        let whole = body.bounds
        picture.frame = whole
        press.frame = whole
        switch item {
        case .app(let app): showApp(app, catalog, art, style)
        case .folder(let folder): showFolder(folder, catalog, art, style)
        }
        press.cornerRadius = picture.cornerRadius
        title.isHidden = !style.showsName
        guard style.showsName else { return }
        let size = max(9, 11.5 * style.zoom)
        title.font = NSFont.systemFont(ofSize: size, weight: .medium)
        title.fontSize = size
        title.contentsScale = style.scale
        title.foregroundColor = CGColor(gray: style.isOnLight ? 0.05 : 1, alpha: 0.95)
        let isStrong = Contrast.isIncreased()
        title.shadowOpacity = isStrong ? 0 : style.isOnLight ? 0 : 0.5
        // A ground of its own under the name.
        title.backgroundColor = isStrong ? CGColor(gray: style.isOnLight ? 1 : 0, alpha: 0.75) : nil
        title.cornerRadius = isStrong ? 4 * style.zoom : 0
        title.frame = CGRect(x: 1, y: y - names, width: max(0, style.size.width - 2), height: (15 * style.zoom).rounded(.up))
    }

    private func showApp(_ app: HomeAppId, _ catalog: HomeCatalog, _ art: HomeIconArt, _ style: Style) {
        tiles.forEach { $0.removeFromSuperlayer() }
        tiles = []
        let info = catalog.info(for: app), icon = art.icon(app, side: style.icon, scale: style.scale)
        picture.contents = icon
        picture.cornerRadius = style.icon * art.corner
        picture.backgroundColor = icon == nil ? CGColor(gray: 0.6, alpha: 0.35) : nil
        picture.opacity = info?.paused == true ? 0.4 : 1
        badge.isHidden = info?.isWork != true
        let side = (style.icon * 0.28).rounded()
        badge.frame = CGRect(x: style.icon - side, y: 0, width: side, height: side)
        badge.cornerRadius = side / 2
        title.string = info?.label ?? app.packageName
    }

    private func showFolder(_ folder: HomeFolder, _ catalog: HomeCatalog, _ art: HomeIconArt, _ style: Style) {
        picture.contents = nil
        picture.opacity = 1
        picture.backgroundColor = CGColor(gray: 1, alpha: 0.32)
        // A square with round corners in every shape: a circle would cut the small icons.
        picture.cornerRadius = style.icon * 0.27
        picture.cornerCurve = .continuous
        badge.isHidden = true
        let shown = folder.apps.prefix(Self.tileCount)
        while tiles.count > shown.count { tiles.removeLast().removeFromSuperlayer() }
        while tiles.count < shown.count {
            let tile = CALayer()
            Self.still(tile)
            body.insertSublayer(tile, below: press)
            tiles.append(tile)
        }
        for (index, app) in shown.enumerated() {
            let frame = tileFrame(index)
            tiles[index].frame = frame
            tiles[index].contents = art.icon(app, side: frame.width, scale: style.scale)
        }
        title.string = folder.name.isEmpty ? words("Folder") : folder.name
    }

    /// In the icon's coordinates.
    private func tileFrame(_ index: Int) -> CGRect {
        let whole = body.bounds.width, edge = whole * 0.14, gap = whole * 0.055
        let side = (whole - 2 * edge - 2 * gap) / 3
        return CGRect(x: edge + CGFloat(index % 3) * (side + gap), y: whole - edge - side - CGFloat(index / 3) * (side + gap), width: side, height: side)
    }

    /// Where an app lands: the icon, or its small one in a folder. In the cell's own coordinates.
    func target(for app: HomeAppId) -> CGRect {
        guard case .folder(let folder) = item, let index = folder.apps.firstIndex(of: app) else { return iconFrame }
        guard index < Self.tileCount else { return iconFrame.insetBy(dx: iconFrame.width * 0.35, dy: iconFrame.height * 0.35) }
        return tileFrame(index).offsetBy(dx: body.frame.minX, dy: body.frame.minY)
    }

    /// Where it is in its parent.
    func draw(in context: CGContext) {
        context.saveGState()
        context.translateBy(x: layer.frame.minX, y: layer.frame.minY)
        layer.render(in: context)
        context.restoreGState()
    }

    /// Goes to a place in its parent, on a spring from where it is seen now.
    func slide(to place: CGPoint, moves: Bool) {
        let old = layer.presentation()?.position ?? layer.position
        layer.position = place
        guard moves, old != place, layer.superlayer != nil else { return }
        spring("position", from: old, to: place)
    }

    /// Comes from the hand to where it belongs.
    func slide(from start: CGPoint, scale: CGFloat, moves: Bool) {
        layer.removeAnimation(forKey: "position")
        guard moves else { return }
        spring("position", from: start, to: layer.position)
        spring("transform.scale", from: scale, to: 1)
    }

    private func spring(_ path: String, from old: Any, to new: Any) {
        let spring = CASpringAnimation(perceptualDuration: 0.32, bounce: 0.12)
        (spring.keyPath, spring.fromValue, spring.toValue) = (path, old, new)
        layer.add(spring, forKey: path)
    }

    /// The app is out of its icon, or a hand carries it. The place stays empty.
    var isAway = false { didSet { body.isHidden = isAway } }

    /// Under a finger an icon gets darker.
    func press(_ isPressed: Bool) { fade(isPressed ? 0.35 : 0) }

    private func fade(_ opacity: Float) {
        guard press.opacity != opacity else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = press.presentation()?.opacity ?? press.opacity
        fade.toValue = opacity
        fade.duration = opacity > 0 ? 0.06 : 0.22
        press.opacity = opacity
        press.add(fade, forKey: "press")
    }

    /// A dragged icon would make a folder with this one.
    func invite(_ isInviting: Bool) { body.transform = isInviting ? CATransform3DMakeScale(1.14, 1.14, 1) : CATransform3DIdentity }

    /// Chosen with the keyboard, or the first match of a search.
    var isSelected = false {
        didSet {
            let isOnLight = style?.isOnLight == true
            layer.backgroundColor = isSelected ? CGColor(gray: isOnLight ? 0 : 1, alpha: 0.2) : nil
            // The grey alone is hard to see on some wallpapers.
            layer.borderWidth = isSelected ? (Contrast.isIncreased() ? 3 : 1.5) : 0
            layer.borderColor = CGColor(gray: isOnLight ? 0 : 1, alpha: Contrast.isIncreased() ? 1 : 0.7)
            layer.cornerRadius = 16 * (style?.zoom ?? 1)
        }
    }
}
