import AppKit
import QuartzCore

/// Home, drawn by the Mac: wallpaper, pages of icons, the Search pill, the dock, folders and the app list. Springs
/// move all of it, so a hand can stop and turn every movement. `HomeView+Layout.swift` says where things are,
/// `HomeView+Input.swift` holds clicks and swipes, `HomeView+Drag.swift` a carried icon.
@MainActor
final class HomeView: NSView {
    let catalog: HomeCatalog
    let art: HomeIconArt
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { needsLayout = true } } }
    var bars = PhoneBars() { didSet { if bars != oldValue { needsLayout = true } } }
    var phoneCorner: CGFloat = ChromeLayout.corner { didSet { if phoneCorner != oldValue { needsLayout = true } } }
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The user opened an app. The place is where its icon is.
    var onLaunch: (HomeAppId, IconPlace) -> Void = { _, _ in }
    /// The app list came or went: the status bar needs other colours.
    var onLook: () -> Void = {}

    let scene = NSView()
    let wallpaper = CALayer()
    let grid = CALayer(), pages = CALayer()
    let capsule = HomeCapsuleView()
    let dock = GlassPanel()
    /// The dock's icons lie over its glass.
    let dockIcons = NSView()
    let blurHost = NSView()
    let blur = HomeBlur()
    let list: HomeListView
    let folder: HomeFolderView
    private let toast = HomeToast()
    /// Holds a carried icon, over everything.
    let hand = NSView()

    private(set) var backdrop: Backdrop?
    /// The wallpaper itself.
    private var picture: CGImage?
    var spots = HomeSpots()
    var cells: [String: HomeCell] = [:]
    /// The app that is out of its icon.
    private(set) var awayApp: HomeAppId?

    private(set) lazy var clock = MotionClock(self)
    /// The page in view, in pages.
    var page = Spring(0, response: 0.36)
    var currentPage: Int { Int(page.target.rounded()) }
    /// An app, a folder or the App Switcher covers Home.
    private var cover = Spring(0, response: 0.32)
    /// The window changes its size, or the connect screen just went.
    private var veil = Spring(0, response: 0.3)
    /// How much of the app list is there.
    var listShare = Spring(0, response: 0.4)

    var pressed: String?
    var swipe: Swipe?
    var drag: IconDrag?

    init(catalog: HomeCatalog) {
        self.catalog = catalog
        art = HomeIconArt(catalog)
        list = HomeListView(catalog: catalog, art: art)
        folder = HomeFolderView(catalog: catalog, art: art)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        for view in [scene, dockIcons, blurHost, hand] { view.wantsLayer = true }
        wallpaper.contentsGravity = .resizeAspectFill
        wallpaper.masksToBounds = true
        grid.masksToBounds = true
        for part in [wallpaper, grid, pages] {
            part.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
        }
        scene.layer?.addSublayer(wallpaper)
        scene.layer?.addSublayer(grid)
        grid.addSublayer(pages)
        for view in [dock, dockIcons, capsule] as [NSView] { scene.addSubview(view) }
        blurHost.layer?.addSublayer(blur.layer)
        for view in [scene, blurHost, list, folder, toast, hand] as [NSView] { addSubview(view) }
        for glass in [dock, capsule.glass, list.fieldGlass, folder.panel] { glass.scene = self }

        blur.draw = { [weak self] in self?.drawing() }
        clock.onStep = { [weak self] in self?.step($0) ?? false }
        capsule.onSearch = { [weak self] in self?.openList(typing: "") }
        connectList()
        connectFolder()
        setWallpaper(nil)
        // A drag whose end went to somebody else must not leave its icon behind.
        for name in [NSWindow.didResignKeyNotification, NSWindow.didResignMainNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowLeft(_:)), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }

    @objc private func windowLeft(_ note: Notification) {
        if note.object as? NSWindow === window { endDrag(drops: false) }
    }

    /// Clicks on glass, words and blur are for this view. The app list and a folder have their own.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview, bounds.contains(convert(point, from: superview)) else { return nil }
        let inside = convert(point, from: superview)
        for view in [folder, list] as [NSView] where !view.isHidden { return view.hitTest(inside) ?? self }
        return capsule.frame.contains(inside) ? capsule : self
    }

    // MARK: - What it shows

    func setWallpaper(_ image: CGImage?) {
        picture = image
        backdrop = Backdrop(wallpaper: image)
        wallpaper.contents = image ?? backdrop?.image
        blur.wallpaper = backdrop?.image
        for glass in [dock, capsule.glass, list.fieldGlass, folder.panel] { glass.behind = backdrop?.image }
        rebuild()
    }

    /// The letters of the status bar have to be dark.
    var isLight: Bool { backdrop?.isDark == false && listShare.target == 0 && cover.target == 0 }

    /// The same for the bar at the bottom.
    var isLightBelow: Bool { backdrop?.isDarkBelow == false && listShare.target == 0 && cover.target == 0 }

    func changed(_ change: HomeCatalog.Change) {
        switch change {
        case .icon(let app):
            art.forget(app)
            show(app)
            list.show(app)
            folder.show(app)
        case .apps, .order:
            if case .apps = change { art.forget() }
            rebuild()
            list.reload()
            folder.reload()
        }
    }

    func say(_ text: String) { toast.say(text, over: self, at: spots.dock.maxY + 12 * zoom, zoom: zoom) }

    // MARK: - Blur

    /// Something covers Home, 0 to 1. Without `after` at once, as under a hand.
    func setCover(_ amount: CGFloat, after response: CGFloat? = nil) {
        if let response { cover.aim(amount, response: response) } else { cover.set(amount) }
        if response == nil { still { place() } } else { clock.run() }
    }

    /// Home gets blurred while the window changes its size.
    func veilUp() {
        guard !reducesMotion() else { return }
        veil.aim(1, response: 0.3)
        clock.run()
    }

    /// It gets sharp again, as when a phone connects. `fromBlur`: it was not in view before.
    func veilDown(fromBlur: Bool = false) {
        if fromBlur, !reducesMotion() { veil.set(1) }
        guard veil.value > 0 || veil.target > 0 else { return }
        blur.isStale = true
        veil.aim(0, response: 0.62)
        still { place() }
        clock.run()
    }

    var blurAmount: CGFloat { max(cover.value, veil.value) }

    // MARK: - The app that is out of its icon

    /// Where the app's icon is. Home turns to its page first: nobody sees that, because an app covers Home.
    func iconPlace(of app: HomeAppId?, package: String) -> IconPlace? {
        let order = catalog.order
        guard let place = app.flatMap({ order.locationOf($0) }) ?? order.locationOf(package: package), let cell = cells[place.itemKey] else { return nil }
        if place.area == .grid {
            let target = place.itemIndex / max(1, spots.pageSize)
            if target != currentPage {
                page.set(CGFloat(target))
                blur.isStale = true
                still { self.place() }
            }
        }
        let own = cell.item.apps.first { $0 == app } ?? cell.item.apps.first { $0.packageName == package }
        guard let own else { return nil }
        return IconPlace(rect: cell.target(for: own).offsetBy(dx: frame(of: cell).minX, dy: frame(of: cell).minY))
    }

    /// Leaves the app's place empty until `takeBack`.
    func sendAway(_ app: HomeAppId?, package: String) {
        takeBack()
        let app = app ?? catalog.order.locationOf(package: package).flatMap { cells[$0.itemKey]?.item.apps.first { $0.packageName == package } }
        awayApp = app
        showAway(true)
    }

    func takeBack() {
        showAway(false)
        awayApp = nil
    }

    private func showAway(_ isAway: Bool) {
        guard let awayApp else { return }
        still { cells[awayApp.key]?.isAway = isAway }
        list.setAway(awayApp, isAway)
        blur.isStale = true
    }

    // MARK: - Steps

    private func step(_ time: CGFloat) -> Bool {
        page.step(time)
        cover.step(time)
        veil.step(time)
        listShare.step(time)
        folder.step(time)
        let rests = [page.settle(within: 0.0008), cover.settle(within: 0.004), veil.settle(within: 0.004), listShare.settle(within: 0.002), folder.settles()]
        place()
        guard rests.allSatisfy({ $0 }) else { return true }
        if listShare.value == 0 { list.leave() }
        if folder.share.value == 0 { folder.leave() }
        return false
    }

    /// Puts everything where the springs say.
    func place() {
        pages.position = CGPoint(x: -page.value * spots.grid.width, y: 0)
        let share = min(max(listShare.value, 0), 1)
        blur.show(max(blurAmount, folder.share.value), list: share)
        // The icons would shine through the app list.
        let icons = 1 - ramp(share, from: 0, to: 0.7)
        for part in [grid, dock.layer, dockIcons.layer, capsule.layer] { part?.opacity = Float(icons) }
        list.place(listShare.value)
        folder.place()
    }

    func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    /// Everything under the app list and folders, in half of its points.
    private func drawing() -> CGImage? {
        let scale: CGFloat = 0.5
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size.width >= 8, size.height >= 8, let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .low
        if let image = picture ?? backdrop?.image {
            let fill = max(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
            let (width, height) = (CGFloat(image.width) * fill, CGFloat(image.height) * fill)
            context.draw(image, in: CGRect(x: (bounds.width - width) / 2, y: (bounds.height - height) / 2, width: width, height: height))
        }
        // Glass exists only on screen, so a plain shade stands in for it.
        for (rect, corner) in [(dock.frame, dock.corner), (capsule.frame, capsule.frame.height / 2)] {
            context.addPath(CGPath(roundedRect: rect, cornerWidth: min(corner, rect.height / 2), cornerHeight: min(corner, rect.height / 2), transform: nil))
            context.setFillColor(gray: 0.15, alpha: 0.35)
            context.fillPath()
        }
        for cell in cells.values {
            let frame = frame(of: cell)
            guard frame.intersects(bounds) else { continue }
            context.saveGState()
            context.translateBy(x: frame.minX, y: frame.minY)
            cell.layer.render(in: context)
            context.restoreGState()
        }
        return context.makeImage()
    }
}

/// One line of text that goes by itself.
private final class HomeToast: NSView {
    private let label = NSTextField(labelWithString: "")
    private var work: DispatchWorkItem?

    init() {
        super.init(frame: .zero)
        isHidden = true
        wantsLayer = true
        layer?.backgroundColor = CGColor(gray: 0.12, alpha: 0.9)
        label.textColor = .white
        label.alignment = .center
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func say(_ text: String, over parent: NSView, at y: CGFloat, zoom: CGFloat) {
        label.stringValue = text
        label.font = .systemFont(ofSize: max(11, 13 * zoom), weight: .medium)
        let size = label.fittingSize, width = min(size.width + 28, parent.bounds.width - 24), height = size.height + 14
        frame = CGRect(x: (parent.bounds.width - width) / 2, y: y, width: width, height: height)
        layer?.cornerRadius = height / 2
        label.frame = CGRect(x: 14, y: 7, width: width - 28, height: size.height)
        isHidden = false
        NSAccessibility.post(element: parent, notification: .announcementRequested, userInfo: [.announcement: text])
        work?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.isHidden = true }
        self.work = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }
}
