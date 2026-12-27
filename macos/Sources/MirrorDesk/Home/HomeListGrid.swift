import AppKit
import QuartzCore

/// The icons of the app list. It is not flipped, so rows count down from its upper edge.
@MainActor
final class HomeListGrid: NSView {
    private let catalog: HomeCatalog, art: HomeIconArt
    private var cells: [HomeCell] = []
    private var columns = 4
    private var cell = CGSize(width: 80, height: 90)
    private var selected: Int?
    private var press: (index: Int, start: CGPoint)?
    private var carries = false

    var onOpen: (HomeAppId) -> Void = { _ in }
    var onMenu: (HomeAppId, NSEvent) -> Void = { _, _ in }
    /// Its commands are VoiceOver's actions.
    var commands: (HomeAppId) -> NSMenu = { _ in NSMenu() }
    /// Places are in the window.
    var onCarry: (HomeAppId, CGPoint) -> Void = { _, _ in }
    var onCarried: (CGPoint, Double) -> Void = { _, _ in }
    var onDropped: () -> Void = {}

    init(catalog: HomeCatalog, art: HomeIconArt) {
        (self.catalog, self.art) = (catalog, art)
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(words("Apps"))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// From the side where reading starts, and back.
    private func column(_ index: Int) -> Int { isRightToLeft ? columns - 1 - index : index }

    func set(_ apps: [HomeAppInfo], columns: Int, width: CGFloat, icon: CGFloat, zoom: CGFloat) {
        self.columns = max(1, columns)
        cell = CGSize(width: width / CGFloat(self.columns), height: (icon + 36 * zoom).rounded())
        let rows = (apps.count + self.columns - 1) / self.columns
        let height = max(enclosingScrollView?.contentView.bounds.height ?? 0, CGFloat(rows) * cell.height)
        setFrameSize(CGSize(width: width, height: height))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let old = Dictionary(cells.map { ($0.item.key, $0) }, uniquingKeysWith: { first, _ in first })
        let style = HomeCell.Style(size: cell, icon: icon, zoom: zoom, scale: window?.backingScaleFactor ?? 2)
        var kept: Set<String> = []
        cells = apps.enumerated().map { index, info in
            let item = HomeItem.app(info.id), each = old[item.key] ?? HomeCell(item)
            kept.insert(item.key)
            each.show(item, style, catalog: catalog, art: art)
            each.isSelected = false
            if each.layer.superlayer == nil { layer?.addSublayer(each.layer) }
            each.layer.position = CGPoint(x: (CGFloat(column(index % self.columns)) + 0.5) * cell.width,
                                          y: height - (CGFloat(index / self.columns) + 0.5) * cell.height)
            return each
        }
        for (key, each) in old where !kept.contains(key) { each.layer.removeFromSuperlayer() }
        selected = nil
        CATransaction.commit()
    }

    private func cell(of app: HomeAppId) -> HomeCell? { cells.first { $0.item == .app(app) } }

    func show(_ app: HomeAppId) {
        guard let cell = cell(of: app), let style = cell.style else { return }
        cell.show(cell.item, style, catalog: catalog, art: art)
    }

    /// The icons in a part of this view, in its own points.
    func draw(_ part: CGRect, in context: CGContext) {
        for cell in cells where cell.layer.frame.intersects(part) { cell.draw(in: context) }
    }

    func setAway(_ app: HomeAppId, _ isAway: Bool) { cell(of: app)?.isAway = isAway }

    func select(_ index: Int?) {
        if let selected, cells.indices.contains(selected) { cells[selected].isSelected = false }
        selected = index
        guard let index, cells.indices.contains(index) else { return }
        cells[index].isSelected = true
        scrollToVisible(cells[index].layer.frame)
    }

    func iconFrame(_ app: HomeAppId) -> CGRect? {
        cell(of: app).map { $0.iconFrame.offsetBy(dx: $0.layer.position.x - cell.width / 2, dy: $0.layer.position.y - cell.height / 2) }
    }

    private func index(at point: CGPoint) -> Int? {
        guard bounds.contains(point) else { return nil }
        let index = Int((bounds.height - point.y) / cell.height) * columns + column(min(columns - 1, max(0, Int(point.x / cell.width))))
        return cells.indices.contains(index) ? index : nil
    }

    private func app(_ index: Int) -> HomeAppId? { cells.indices.contains(index) ? cells[index].item.apps.first : nil }

    // MARK: - VoiceOver

    override func accessibilityChildren() -> [Any]? {
        cells.indices.compactMap { index in
            guard let app = app(index) else { return nil }
            return PressElement(catalog.spokenName(of: app), frame: cells[index].layer.frame, in: self, isSelected: index == selected,
                                actions: HomeMenu.actions(of: commands(app))) { [weak self] in self?.onOpen(app) }
        }
    }

    override func accessibilityHitTest(_ point: NSPoint) -> Any? { child(at: point) }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        // Beside the icons it is the list's.
        guard let index = index(at: point) else { return super.mouseDown(with: event) }
        press = (index, event.locationInWindow)
        carries = false
        cells[index].press(true)
    }

    override func mouseDragged(with event: NSEvent) {
        if carries { return onCarried(event.locationInWindow, event.timestamp) }
        guard let press else { return super.mouseDragged(with: event) }
        guard hypot(event.locationInWindow.x - press.start.x, event.locationInWindow.y - press.start.y) > 10, let app = app(press.index) else { return }
        releaseAll()
        carries = true
        onCarry(app, event.locationInWindow)
    }

    /// AppKit sends it here even when the list is gone.
    override func mouseUp(with event: NSEvent) {
        if carries {
            carries = false
            return onDropped()
        }
        guard let press else { return super.mouseUp(with: event) }
        releaseAll()
        if let app = app(press.index) { onOpen(app) }
    }

    func releaseAll() {
        if let press, cells.indices.contains(press.index) { cells[press.index].press(false) }
        press = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        if let app = index(at: convert(event.locationInWindow, from: nil)).flatMap(app) { onMenu(app, event) }
    }
}
