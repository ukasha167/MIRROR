import AppKit
import QuartzCore

/// All apps and the search, over the blurred wallpaper. A swipe up on Home brings it, and a swipe down from its top
/// takes it away, both under the hand. `HomeListGrid` holds the icons.
@MainActor
final class HomeListView: NSView, NSTextFieldDelegate {
    let catalog: HomeCatalog
    let fieldGlass = GlassPanel(dim: 0.3)
    private let glassIcon = NSImageView()
    let field = NSTextField()
    let scroll = ListScrollView()
    let grid: HomeListGrid
    private let nothing = NSTextField(labelWithString: words("No apps found"))

    private var zoom: CGFloat = 1, top: CGFloat = 0, bottom: CGFloat = 0, columns = 4, icon: CGFloat = 58
    private(set) var results: [HomeAppInfo] = []
    private var needsReload = true
    private(set) var selected: Int?

    var onClose: () -> Void = {}
    var onLaunch: (HomeAppId, IconPlace) -> Void = { _, _ in }
    var onUninstall: (HomeAppId) -> Void = { _ in }
    /// The hand pulls the list down: how much of it is left.
    var onPull: (CGFloat) -> Void = { _ in }
    /// The hand let go, with this speed in lists a second.
    var onLetGo: (CGFloat) -> Void = { _ in }
    /// The hand takes an app out. This view goes, but AppKit sends the rest of the drag here all the same.
    var onCarry: (HomeAppId, CGPoint) -> Void = { _, _ in }
    var onCarried: (CGPoint, Double) -> Void = { _, _ in }
    var onDropped: () -> Void = {}

    init(catalog: HomeCatalog, art: HomeIconArt) {
        self.catalog = catalog
        grid = HomeListGrid(catalog: catalog, art: art)
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        glassIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        glassIcon.contentTintColor = .white.withAlphaComponent(0.8)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = .white
        field.appearance = NSAppearance(named: .darkAqua)
        field.placeholderAttributedString = NSAttributedString(string: words("Search"), attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.6)])
        field.delegate = self
        field.setAccessibilityLabel(words("Search apps"))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(words("All apps"))
        scroll.drawsBackground = false
        // As on a phone. With a mouse macOS would show a wide bar all the time.
        scroll.hasVerticalScroller = false
        scroll.verticalScrollElasticity = .allowed
        scroll.documentView = grid
        nothing.textColor = .white.withAlphaComponent(0.7)
        nothing.alignment = .center
        nothing.isHidden = true
        for view in [fieldGlass, scroll, nothing] as [NSView] { addSubview(view) }
        for view in [glassIcon, field] as [NSView] { fieldGlass.content.addSubview(view) }

        grid.onOpen = { [weak self] in self?.launch($0) }
        grid.onMenu = { [weak self] app, event in
            guard let self else { return }
            NSMenu.popUpContextMenu(menu(for: app), with: event, for: self)
        }
        grid.commands = { [weak self] in self?.menu(for: $0) ?? NSMenu() }
        grid.onCarry = { [weak self] in if let self { onCarry($0, convert($1, from: nil)) } }
        grid.onCarried = { [weak self] in if let self { onCarried(convert($0, from: nil), $1) } }
        grid.onDropped = { [weak self] in self?.onDropped() }
        scroll.onPull = { [weak self] down in
            guard let self else { return }
            onPull(1 - min(1, max(0, down / (bounds.height * HomeView.listReach))))
        }
        scroll.onLetGo = { [weak self] speed in
            guard let self else { return }
            onLetGo(-speed / (bounds.height * HomeView.listReach))
        }
        scroll.onWheelUp = { [weak self] in self?.onClose() }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }

    // MARK: - Coming and going

    /// Fills the list before it can be seen.
    func prepare() {
        guard isHidden else { return }
        isHidden = false
        field.stringValue = ""
        selected = nil
        update()
        scroll.forgetSwipe()
        scroll.toTop()
    }

    /// Text: the keyboard goes to the search field, and starts with it.
    func enter(typing text: String?) {
        guard let text else {
            window?.makeFirstResponder(self)
            return
        }
        if !text.isEmpty { field.stringValue = text }
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
        if !text.isEmpty { typed() }
    }

    func leave() {
        isHidden = true
        scroll.forgetSwipe()
        grid.releaseAll()
    }

    /// `share` of it is there. It comes from below and gets clear on the way.
    func place(_ share: CGFloat) {
        layer?.transform = CATransform3DMakeTranslation(0, -(1 - share) * bounds.height * HomeView.listReach, 0)
        layer?.opacity = Float(ramp(share, from: 0.1, to: 0.8))
    }

    func set(zoom: CGFloat, top: CGFloat, bottom: CGFloat, columns: Int, icon: CGFloat) {
        (self.zoom, self.top, self.bottom, self.columns, self.icon) = (zoom, top, bottom, columns, icon)
        arrange()
    }

    // MARK: - What it shows

    func reload() {
        needsReload = true
        if !isHidden { update() }
    }

    func show(_ app: HomeAppId) { grid.show(app) }
    func setAway(_ app: HomeAppId, _ isAway: Bool) { grid.setAway(app, isAway) }

    private func update() {
        let query = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = query.isEmpty ? catalog.allApps : HomeSearch.find(query, in: catalog.allApps)
        if needsReload || found != results {
            results = found
            needsReload = false
            arrange()
        }
        if results.isEmpty, nothing.isHidden { announce(nothing.stringValue) }
        nothing.isHidden = !results.isEmpty
        grid.select(selected)
    }

    private func typed() {
        selected = field.stringValue.isEmpty ? nil : 0
        update()
        scroll.toTop()
    }

    private func arrange() {
        guard bounds.width > 0 else { return }
        let edge = (14 * zoom).rounded(), height = max(30, (40 * zoom).rounded()), width = min(bounds.width - 2 * edge, 460 * zoom)
        fieldGlass.frame = CGRect(x: ((bounds.width - width) / 2).rounded(), y: bounds.height - top - height - (6 * zoom).rounded(), width: width, height: height)
        fieldGlass.corner = height / 2
        let side = (17 * zoom).rounded()
        glassIcon.symbolConfiguration = .init(pointSize: max(11, 14 * zoom), weight: .medium)
        glassIcon.frame = turned(CGRect(x: (12 * zoom).rounded(), y: ((height - side) / 2).rounded(), width: side, height: side), in: width)
        field.font = .systemFont(ofSize: max(12, 15 * zoom))
        let line = field.fittingSize.height, start = (12 * zoom).rounded() + side + (6 * zoom).rounded()
        field.frame = turned(CGRect(x: start, y: ((height - line) / 2).rounded(), width: width - start - 14 * zoom, height: line), in: width)
        let margin = (bounds.width * 0.035).rounded(), high = fieldGlass.frame.minY - (8 * zoom).rounded()
        scroll.frame = CGRect(x: margin, y: 0, width: bounds.width - 2 * margin, height: max(40, high))
        // The last row can go above the bar at the bottom.
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: bottom, right: 0)
        nothing.font = .systemFont(ofSize: max(12, 14 * zoom))
        nothing.frame = CGRect(x: 0, y: bounds.height * 0.55, width: bounds.width, height: 24)
        grid.set(results, columns: columns, width: scroll.bounds.width, icon: icon, zoom: zoom)
        grid.select(selected)
    }

    private func launch(_ app: HomeAppId) {
        let place = grid.iconFrame(app).map { convert($0, from: grid) } ?? CGRect(x: bounds.midX - icon / 2, y: bounds.midY, width: icon, height: icon)
        window?.makeFirstResponder(self)
        onLaunch(app, IconPlace(rect: place))
    }

    // MARK: - Keys and clicks

    func controlTextDidChange(_ note: Notification) { typed() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(cancelOperation(_:)): onClose()
        case #selector(insertNewline(_:)): openSelected()
        case #selector(moveDown(_:)): select(by: columns)
        case #selector(moveUp(_:)): select(by: -columns)
        case #selector(insertTab(_:)): select(by: 1)
        case #selector(insertBacktab(_:)): select(by: -1)
        default: return false
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 53: onClose()
        case 36, 76: openSelected()
        case 123: select(by: isRightToLeft ? 1 : -1)
        case 124: select(by: isRightToLeft ? -1 : 1)
        case 125: select(by: columns)
        case 126: select(by: -columns)
        default:
            guard let text = event.characters, let first = text.unicodeScalars.first, CharacterSet.alphanumerics.contains(first) else { return }
            enter(typing: text)
        }
    }

    private func select(by step: Int) {
        guard !results.isEmpty else { return }
        selected = min(max((selected ?? -step) + step, 0), results.count - 1)
        grid.select(selected)
        // The keyboard stays in the search field, so VoiceOver would say nothing.
        if let selected { announce(catalog.spokenName(of: results[selected].id)) }
    }

    override func accessibilityPerformCancel() -> Bool {
        onClose()
        return true
    }

    private func menu(for app: HomeAppId) -> NSMenu {
        HomeMenu.inList(app, catalog, open: { [weak self] in self?.launch(app) }, uninstall: { [weak self] in self?.onUninstall($0) })
    }

    override func showContextMenuForSelection(_ sender: Any?) {
        guard let app = selected.flatMap({ results.indices.contains($0) ? results[$0].id : nil }), let place = grid.iconFrame(app) else { return }
        menu(for: app).popUp(positioning: nil, at: CGPoint(x: place.midX, y: place.midY), in: grid)
    }

    private func openSelected() {
        if let app = selected.flatMap({ results.indices.contains($0) ? results[$0] : nil }) ?? results.first { launch(app.id) }
    }

    /// Beside the icons: a click closes, a drag down pulls the list away.
    private var pull: (start: CGFloat, speed: HandSpeed)?

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        pull = (event.locationInWindow.y, HandSpeed())
    }

    override func mouseDragged(with event: NSEvent) {
        guard pull != nil else { return }
        let down = (pull?.start ?? 0) - event.locationInWindow.y
        pull?.speed.moved(to: CGVector(dx: 0, dy: -down), at: event.timestamp)
        if down > 4 { scroll.onPull(down) }
    }

    override func mouseUp(with event: NSEvent) {
        guard let pull else { return }
        self.pull = nil
        if pull.start - event.locationInWindow.y > 4 { scroll.onLetGo(-pull.speed.at(event.timestamp).dy) }
    }
}

/// Scrolls the icons. A swipe down that begins at the top pulls the whole list away instead.
final class ListScrollView: NSScrollView {
    var onPull: (CGFloat) -> Void = { _ in }
    /// Downwards, in points a second.
    var onLetGo: (CGFloat) -> Void = { _ in }
    var onWheelUp: () -> Void = {}
    private enum Swipe {
        /// Two fingers that began elsewhere, and what the trackpad sends after them.
        case foreign
        case undecided, scrolls, pulls(CGFloat)
    }
    private var swipe = Swipe.foreign
    var isPulling: Bool { if case .pulls = swipe { true } else { false } }
    private var speed = HandSpeed()
    private var lastWheel = 0.0

    var isAtTop: Bool { contentView.bounds.maxY >= (documentView?.frame.maxY ?? 0) - 1 }

    /// The list comes or goes. What still arrives is about something else.
    func forgetSwipe() { swipe = .foreign }

    func toTop() {
        contentView.scroll(to: CGPoint(x: 0, y: max(0, (documentView?.frame.maxY ?? 0) - contentView.bounds.height)))
        reflectScrolledClipView(contentView)
    }

    override func scrollWheel(with event: NSEvent) {
        if event.phase.isEmpty, event.momentumPhase.isEmpty { return wheel(event) }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) { (swipe, speed) = (.undecided, HandSpeed()) }
        if case .foreign = swipe { return }
        let isOver = !event.phase.isDisjoint(with: [.ended, .cancelled])
        if case .undecided = swipe, event.hand.dy != 0 { swipe = event.hand.dy < 0 && isAtTop ? .pulls(0) : .scrolls }
        // The list may be gone when the trackpad still sends the rest.
        guard case .pulls(let old) = swipe else { return super.scrollWheel(with: event) }
        guard event.momentumPhase.isEmpty else { return }
        let down = old - event.hand.dy
        swipe = .pulls(down)
        if event.hand != .zero {
            speed.moved(to: CGVector(dx: 0, dy: down), at: event.timestamp)
            onPull(down)
        }
        if isOver {
            swipe = .foreign
            onLetGo(speed.at(event.timestamp).dy)
        }
    }

    /// At the top, one more step up closes the list. Not the last steps of the way up.
    private func wheel(_ event: NSEvent) {
        let rested = event.timestamp - lastWheel > 0.3
        lastWheel = event.timestamp
        if rested, isAtTop, event.scrollingDeltaY > 0 { onWheelUp() } else { super.scrollWheel(with: event) }
    }
}
