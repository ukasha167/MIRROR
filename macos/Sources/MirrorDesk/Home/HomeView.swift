import AppKit
import MirrorRenderer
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
    var reducesMotion: () -> Bool = { MotionSettings.reducesMotion }

    /// The user opened an app. The place is where its icon is.
    var onLaunch: (HomeAppId, IconPlace) -> Void = { _, _ in }
    /// The app list came or went: the status bar needs other colours.
    var onLook: () -> Void = {}
    /// A swipe down opens Quick Settings.
    var onPull: (QuickPull) -> Void = { _ in }

    let scene = NSView()
    let wallpaper = CALayer()
    let grid = CALayer(), pages = CALayer()
    let capsule = HomeCapsuleView()
    let dock = GlassPanel()
    /// The dock's icons lie over its glass.
    let dockIcons = NSView()
    let blurHost = NSView()
    let blur = HomeBlur()
    /// Over the app list and folders too, while the window changes its size.
    let veilHost = NSView(), veilBlur = HomeBlur()
    let list: HomeListView
    let folder: HomeFolderView
    private let toast = HomeToast()
    let dropBar = HomeDropBar()
    var alert: HomeAlertView?
    /// Holds a carried icon, over everything.
    let hand = NSView()

    private(set) var backdrop: Backdrop?
    /// The wallpaper itself.
    private(set) var picture: CGImage?
    var spots = HomeSpots()
    var cells: [String: HomeCell] = [:]
    /// Where the items of the pages are, by key.
    var gridPlaces: [String: Int] = [:]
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
    /// Chosen with the keyboard, by the item's key (see HomeView+Keys.swift).
    var selected: String?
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
        for view in [scene, dockIcons, blurHost, veilHost, hand] { view.wantsLayer = true }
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
        veilHost.layer?.addSublayer(veilBlur.layer)
        for view in [scene, blurHost, list, folder, veilHost, toast, dropBar, hand] as [NSView] { addSubview(view) }
        for glass in [dock, capsule.glass, list.fieldGlass, folder.panel] + dropBar.glass { glass.scene = self }

        blur.draw = { [weak self] in self?.drawing() }
        veilBlur.draw = { [weak self] in self?.drawing(withOverlays: true) }
        clock.onStep = { [weak self] in self?.step($0) ?? false }
        capsule.onSearch = { [weak self] in self?.openList(typing: "") }
        folder.reducesMotion = { [weak self] in self?.reducesMotion() ?? false }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(words("Home"))
        connectList()
        connectFolder()
        setWallpaper(nil)
        Contrast.follow(self, #selector(contrastChanged))
        // A drag whose end went to somebody else must not leave its icon behind.
        for name in [NSWindow.didResignKeyNotification, NSWindow.didResignMainNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowLeft(_:)), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }

    @objc private func contrastChanged() {
        rebuild()
        list.reload()
        folder.reload()
    }

    @objc private func windowLeft(_ note: Notification) {
        if note.object as? NSWindow === window { endDrag(drops: false) }
    }

    /// Clicks on glass, words and blur are for this view. The app list and a folder have their own.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview, bounds.contains(convert(point, from: superview)) else { return nil }
        let inside = convert(point, from: superview)
        if let alert { return alert.hitTest(inside) ?? alert }
        // macOS looks for the view again for each event of two fingers. The one where they began keeps them.
        if swipe != nil || drag != nil { return self }
        if folder.isOpen { return folder.hitTest(inside) ?? self }
        // A list on its way in or out is not there yet for a click.
        if !list.isHidden, listShare.target == 1 || list.scroll.isPulling { return list.hitTest(inside) ?? self }
        return capsule.frame.contains(inside) ? capsule : self
    }

    // MARK: - What it shows

    func setWallpaper(_ image: CGImage?) {
        picture = image
        backdrop = Backdrop(wallpaper: image)
        wallpaper.contents = image ?? backdrop?.image
        blur.wallpaper = backdrop?.image
        for glass in [dock, capsule.glass] + dropBar.glass { glass.show(image ?? backdrop?.image, blurred: backdrop?.image) }
        for glass in [list.fieldGlass, folder.panel] { glass.show(backdrop?.image, blurred: backdrop?.image) }
        capsule.isOnLight = backdrop?.isBrightAtSearch == true
        dropBar.isOnLight = backdrop?.isBrightAtTop == true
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
    /// `isLost`: the connection broke.
    func veilUp(isLost: Bool = false) {
        guard !reducesMotion() else { return }
        veil.aim(1, response: isLost ? 0.24 : 0.3)
        clock.run()
    }

    /// It gets sharp again, as when a phone connects. `fromBlur`: it was not in view before.
    func veilDown(fromBlur: Bool = false, isBack: Bool = false) {
        if fromBlur, !reducesMotion() { veil.set(1) }
        guard veil.value > 0 || veil.target > 0 else { return }
        drawingChanged()
        veil.aim(0, response: isBack ? 0.18 : 0.62)
        still { place() }
        clock.run()
    }

    var blurAmount: CGFloat { max(cover.value, veil.value) }

    // MARK: - The app that is out of its icon

    /// Where the app's icon is. Home turns to its page first: nobody sees that, because an app covers Home.
    func iconPlace(of app: HomeAppId?, package: String) -> IconPlace? {
        let order = catalog.order
        guard let place = app.flatMap({ order.locationOf($0) }) ?? order.locationOf(package: package), let cell = cells[place.itemKey] else { return nil }
        if let index = gridPlaces[place.itemKey] {
            let target = index / max(1, spots.pageSize)
            if target != currentPage {
                page.set(CGFloat(target))
                drawingChanged()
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
        drawingChanged()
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
        // AppKit sends no more of a drag to a view that hides itself. `endDrag` lets the clock run once more.
        guard drag == nil else { return false }
        if listShare.value == 0 { list.leave() }
        if folder.share.value == 0 { folder.leave() }
        return false
    }

    /// Puts everything where the springs say.
    func place() {
        pages.position = CGPoint(x: -page.value * spots.grid.width, y: 0)
        let share = min(max(listShare.value, 0), 1)
        let isCovered = share > 0 || folder.share.value > 0
        blur.show(max(isCovered ? cover.value : blurAmount, folder.share.value), list: share)
        veilBlur.show(isCovered ? veil.value : 0, list: 0)
        // The icons would shine through the app list.
        let icons = 1 - ramp(share, from: 0, to: 0.7)
        for part in [grid, dock.layer, dockIcons.layer, capsule.layer] { part?.opacity = Float(icons) }
        list.place(listShare.value)
        folder.place()
    }

    /// With Reduce Motion everything is in its new place at once, and the old look fades into the new one.
    func crossFade() {
        guard reducesMotion(), window?.isVisible == true else { return }
        let fade = CATransition()
        (fade.type, fade.duration) = (.fade, 0.2)
        layer?.add(fade, forKey: "crossFade")
    }

    func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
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
        label.maximumNumberOfLines = 3
        label.preferredMaxLayoutWidth = parent.bounds.width - 52
        let size = label.fittingSize, width = min(size.width + 28, parent.bounds.width - 24), height = size.height + 14
        frame = CGRect(x: (parent.bounds.width - width) / 2, y: y, width: width, height: height)
        layer?.cornerRadius = min(height / 2, 18)
        label.frame = CGRect(x: 14, y: 7, width: width - 28, height: size.height)
        isHidden = false
        parent.announce(text)
        work?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.isHidden = true }
        self.work = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }
}
