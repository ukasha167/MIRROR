import AppKit
import QuartzCore

/// An open folder: a sheet of glass that grows out of its icon, with the name above it. Home's clock moves it.
@MainActor
final class HomeFolderView: NSView, NSTextFieldDelegate {
    let catalog: HomeCatalog
    private let art: HomeIconArt
    let panel = GlassPanel(dim: 0.34)
    private let name = NSTextField()
    /// Everything that grows.
    private let sheet = NSView()
    private(set) var cells: [HomeCell] = []
    /// Chosen with the keyboard.
    private(set) var selected: Int?
    var reducesMotion: () -> Bool = { false }
    var nameField: NSTextField { name }
    private(set) var id: Int?
    private var origin = CGRect.zero
    private(set) var columns = 3
    private var zoom: CGFloat = 1, icon: CGFloat = 58
    /// 0 in the icon, 1 open.
    private(set) var share = Spring(0, response: 0.38, damping: 0.86)
    private var press: (index: Int, start: CGPoint)?
    /// The app under the hand, inside of the folder.
    private(set) var lifted: HomeAppId?
    /// The app left the folder, and Home carries it.
    private var carries = false
    private var cell = CGSize(width: 1, height: 1), edge: CGFloat = 0

    var onClose: () -> Void = {}
    var onLaunch: (HomeAppId, IconPlace) -> Void = { _, _ in }
    /// The hand takes an app out. AppKit sends the rest of the drag here all the same.
    var onCarry: (HomeAppId, CGPoint) -> Void = { _, _ in }
    var onCarried: (CGPoint, Double) -> Void = { _, _ in }
    var onDropped: () -> Void = {}

    init(catalog: HomeCatalog, art: HomeIconArt) {
        (self.catalog, self.art) = (catalog, art)
        super.init(frame: .zero)
        wantsLayer = true
        sheet.wantsLayer = true
        isHidden = true
        name.isBordered = false
        name.drawsBackground = false
        name.focusRingType = .none
        name.alignment = .center
        name.textColor = .white
        name.appearance = NSAppearance(named: .darkAqua)
        name.placeholderString = words("Folder")
        name.delegate = self
        name.setAccessibilityLabel(words("Folder name"))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        addSubview(sheet)
        for view in [panel, name] as [NSView] { sheet.addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    var isOpen: Bool { id != nil && share.target > 0 }

    // MARK: - Coming and going

    func open(_ id: Int, from origin: CGRect) {
        guard let folder = catalog.order.folder(id) else { return }
        (self.id, self.origin) = (id, origin)
        name.stringValue = folder.name
        isHidden = false
        selected = nil
        share.aim(1, response: reducesMotion() ? 0.01 : 0.38, damping: 0.86)
        reload()
        window?.makeFirstResponder(self)
    }

    func close() {
        guard isOpen else { return }
        rename()
        share.aim(0, response: reducesMotion() ? 0.01 : 0.32, damping: 1)
        onClose()
    }

    func leave() {
        share.set(0)
        isHidden = true
        id = nil
        cells.forEach { $0.layer.removeFromSuperlayer() }
        cells = []
        (press, lifted) = (nil, nil)
    }

    func step(_ time: CGFloat) { share.step(time) }
    func settles() -> Bool { share.settle(within: 0.002) }

    func place() {
        guard !isHidden, sheet.bounds.width > 0 else { return }
        let part = share.value, scale = mix(origin.width / max(1, panel.frame.width), 1, part)
        let (middle, own) = (CGPoint(x: origin.midX, y: origin.midY), CGPoint(x: panel.frame.midX, y: panel.frame.midY))
        let x = mix(middle.x, own.x, part) - own.x * scale, y = mix(middle.y, own.y, part) - own.y * scale
        // AppKit's layers grow from their lower left corner.
        sheet.layer?.transform = CATransform3DScale(CATransform3DMakeTranslation(x, y, 0), scale, scale, 1)
        sheet.layer?.opacity = Float(ramp(part, from: 0, to: 0.35))
    }

    // MARK: - What it shows

    func set(zoom: CGFloat, columns: Int, icon: CGFloat) {
        (self.zoom, self.columns, self.icon) = (zoom, columns, icon)
        arrange()
    }

    func reload() {
        guard let id else { return }
        guard let folder = catalog.order.folder(id) else { return close() }
        let old = Dictionary(cells.map { ($0.item.key, $0) }, uniquingKeysWith: { first, _ in first })
        cells = folder.apps.map { old[HomeItem.app($0).key] ?? HomeCell(.app($0)) }
        let kept = Set(cells.map(\.item.key))
        for (key, cell) in old where !kept.contains(key) { cell.layer.removeFromSuperlayer() }
        for cell in cells {
            cell.isAway = false
            if cell.layer.superlayer == nil { panel.content.layer?.addSublayer(cell.layer) }
        }
        arrange(moves: lifted != nil && !reducesMotion())
        select(selected.map { min($0, cells.count - 1) })
    }

    func show(_ app: HomeAppId) {
        for cell in cells where cell.item == .app(app) { if let style = cell.style { cell.show(cell.item, style, catalog: catalog, art: art) } }
    }

    /// The icons, in points of the panel.
    func draw(in context: CGContext) { cells.forEach { $0.draw(in: context) } }

    private func arrange(moves: Bool = false) {
        guard bounds.width > 0, id != nil else { return }
        // A frame counts only without the transform.
        sheet.layer?.transform = CATransform3DIdentity
        sheet.frame = bounds
        let width = min(bounds.width - 2 * (26 * zoom).rounded(), 400 * zoom), edge = (14 * zoom).rounded()
        self.edge = edge
        let rows = max(columns == 3 ? 3 : 2, (cells.count + columns - 1) / columns)
        let most = bounds.height * 0.7
        let cell = CGSize(width: (width - 2 * edge) / CGFloat(columns), height: min(icon + 36 * zoom, (most - 2 * edge) / CGFloat(rows)))
        self.cell = cell
        let height = CGFloat(rows) * cell.height + 2 * edge
        panel.frame = CGRect(x: ((bounds.width - width) / 2).rounded(), y: ((bounds.height - height) / 2).rounded(), width: width, height: height)
        panel.corner = (36 * zoom).rounded()
        name.font = .systemFont(ofSize: max(16, 26 * zoom), weight: .semibold)
        name.frame = CGRect(x: panel.frame.minX, y: panel.frame.maxY + (14 * zoom).rounded(), width: width, height: (36 * zoom).rounded())
        let style = HomeCell.Style(size: cell, icon: icon, zoom: zoom, scale: window?.backingScaleFactor ?? 2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, each) in cells.enumerated() {
            each.show(each.item, style, catalog: catalog, art: art)
            // The lifted one is where the hand is.
            if let lifted, each.item == .app(lifted) { continue }
            each.slide(to: place(index), moves: moves)
        }
        place()
        CATransaction.commit()
    }

    /// The middle of a cell, on the panel.
    private func place(_ index: Int) -> CGPoint {
        CGPoint(x: edge + (CGFloat(index % columns) + 0.5) * cell.width, y: panel.frame.height - edge - (CGFloat(index / columns) + 0.5) * cell.height)
    }

    // MARK: - The name

    private func rename() {
        guard let id else { return }
        let text = HomeOrder.cleanFolderName(name.stringValue)
        catalog.edit { $0.renameFolder(folderId: id, name: text) }
    }

    func controlTextDidEndEditing(_ note: Notification) { rename() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        let leaves = [#selector(insertNewline(_:)), #selector(cancelOperation(_:)), #selector(insertTab(_:)), #selector(insertBacktab(_:))]
        guard leaves.contains(command) else { return false }
        window?.makeFirstResponder(self)
        return true
    }

    func focusName() { window?.makeFirstResponder(name) }

    func select(_ index: Int?) {
        selected = index
        still { for (each, cell) in cells.enumerated() where cell.isSelected != (each == index) { cell.isSelected = each == index } }
    }

    // MARK: - Mouse

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isOpen else { return nil }
        let inside = superview.map { convert(point, from: $0) } ?? point
        return name.frame.contains(inside) ? super.hitTest(point) ?? self : self
    }

    private func index(at point: CGPoint) -> Int? {
        let inside = CGPoint(x: point.x - panel.frame.minX, y: point.y - panel.frame.minY)
        return cells.firstIndex { $0.layer.frame.contains(inside) }
    }

    /// Of an app's icon, in this view.
    func middle(of app: HomeAppId) -> CGPoint? {
        cells.first { $0.item == .app(app) }.map { CGPoint(x: panel.frame.minX + $0.layer.frame.midX, y: panel.frame.minY + $0.layer.frame.midY) }
    }

    /// Of a cell, in this view.
    func frame(at index: Int) -> CGRect { cells[index].layer.frame.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY) }

    func menu(at index: Int) -> NSMenu? {
        guard let id, let app = app(index) else { return nil }
        return HomeMenu.inFolder(app, id, catalog) { [weak self] in self?.launch(index) }
    }

    func app(_ index: Int) -> HomeAppId? { cells.indices.contains(index) ? cells[index].item.apps.first : nil }

    func launch(_ index: Int) {
        guard let app = app(index) else { return }
        let cell = cells[index], frame = cell.layer.frame
        let place = cell.iconFrame.offsetBy(dx: panel.frame.minX + frame.minX, dy: panel.frame.minY + frame.minY)
        onLaunch(app, IconPlace(rect: place))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        select(nil)
        putDown()
        carries = false
        let point = convert(event.locationInWindow, from: nil)
        guard panel.frame.contains(point) else { return close() }
        guard let index = index(at: point) else { return }
        press = (index, point)
        cells[index].press(true)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if carries { return onCarried(point, event.timestamp) }
        if lifted == nil {
            guard let press, let app = app(press.index), hypot(point.x - press.start.x, point.y - press.start.y) > 8 else { return }
            lift(app, press.index)
        }
        guard let app = lifted, let id else { return }
        guard panel.frame.contains(point) else {
            let cell = cells.first { $0.item == .app(app) }
            putDown()
            carries = true
            close()
            // Home shows it from here on.
            cell?.isAway = true
            return onCarry(app, point)
        }
        let inside = CGPoint(x: point.x - panel.frame.minX, y: point.y - panel.frame.minY)
        still { cells.first { $0.item == .app(app) }?.layer.position = inside }
        let column = min(max(Int((inside.x - edge) / cell.width), 0), columns - 1), row = max(0, Int((panel.frame.height - edge - inside.y) / cell.height))
        let target = min(row * columns + column, cells.count - 1)
        if cells[target].item != .app(app) { catalog.edit { $0.moveInFolder(folderId: id, app: app, to: target) } }
    }

    override func mouseUp(with event: NSEvent) {
        if carries {
            carries = false
            return onDropped()
        }
        if lifted != nil { return putDown() }
        guard let press else { return }
        self.press = nil
        if cells.indices.contains(press.index) { cells[press.index].press(false) }
        launch(press.index)
    }

    // MARK: - An app under the hand

    private func lift(_ app: HomeAppId, _ index: Int) {
        press = nil
        lifted = app
        let cell = cells[index]
        cell.press(false)
        still {
            // Over the others.
            panel.content.layer?.addSublayer(cell.layer)
            cell.layer.transform = CATransform3DMakeScale(1.12, 1.12, 1)
        }
    }

    /// The app goes to its place in the folder.
    private func putDown() {
        guard let app = lifted else { return }
        lifted = nil
        guard let index = cells.firstIndex(where: { $0.item == .app(app) }) else { return }
        still { cells[index].layer.transform = CATransform3DIdentity }
        cells[index].slide(to: place(index), moves: !reducesMotion())
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = index(at: convert(event.locationInWindow, from: nil)).flatMap(menu) else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}
