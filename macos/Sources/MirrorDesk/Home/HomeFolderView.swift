import AppKit
import QuartzCore

/// An open folder: a sheet of glass that grows out of its icon, with the name above it. Home's clock moves it.
@MainActor
final class HomeFolderView: NSView, NSTextFieldDelegate {
    private let catalog: HomeCatalog, art: HomeIconArt
    let panel = GlassPanel()
    private let name = NSTextField()
    /// Everything that grows.
    private let sheet = NSView()
    private var cells: [HomeCell] = []
    private(set) var id: Int?
    private var origin = CGRect.zero
    private var zoom: CGFloat = 1, columns = 3, icon: CGFloat = 58
    /// 0 in the icon, 1 open.
    private(set) var share = Spring(0, response: 0.38, damping: 0.86)
    private var press: (index: Int, start: CGPoint)?
    private var carries = false

    var onClose: () -> Void = {}
    var onLaunch: (HomeAppId, IconPlace) -> Void = { _, _ in }
    var onCarry: (Int, HomeAppId, CGPoint) -> Void = { _, _, _ in }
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
        name.placeholderString = "Folder"
        name.delegate = self
        name.setAccessibilityLabel("Folder name")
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
        share.aim(1, response: 0.38, damping: 0.86)
        reload()
        window?.makeFirstResponder(self)
    }

    func close() {
        guard isOpen else { return }
        rename()
        share.aim(0, response: 0.32, damping: 1)
        onClose()
    }

    func leave() {
        share.set(0)
        isHidden = true
        id = nil
        cells.forEach { $0.layer.removeFromSuperlayer() }
        cells = []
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
        for cell in cells where cell.layer.superlayer == nil { panel.content.layer?.addSublayer(cell.layer) }
        arrange()
    }

    func show(_ app: HomeAppId) {
        for cell in cells where cell.item == .app(app) { if let style = cell.style { cell.show(cell.item, style, catalog: catalog, art: art) } }
    }

    private func arrange() {
        guard bounds.width > 0, id != nil else { return }
        // A frame counts only without the transform.
        sheet.layer?.transform = CATransform3DIdentity
        sheet.frame = bounds
        let width = min(bounds.width - 2 * (26 * zoom).rounded(), 400 * zoom), edge = (14 * zoom).rounded()
        let rows = max(columns == 3 ? 3 : 2, (cells.count + columns - 1) / columns)
        let most = bounds.height * 0.7
        let cell = CGSize(width: (width - 2 * edge) / CGFloat(columns), height: min(icon + 36 * zoom, (most - 2 * edge) / CGFloat(rows)))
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
            each.layer.position = CGPoint(x: edge + (CGFloat(index % columns) + 0.5) * cell.width,
                                          y: height - edge - (CGFloat(index / columns) + 0.5) * cell.height)
        }
        place()
        CATransaction.commit()
    }

    // MARK: - The name

    private func rename() {
        guard let id else { return }
        let text = HomeOrder.cleanFolderName(name.stringValue)
        catalog.edit { $0.renameFolder(folderId: id, name: text) }
    }

    func controlTextDidEndEditing(_ note: Notification) { rename() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(insertNewline(_:)) || command == #selector(cancelOperation(_:)) else { return false }
        window?.makeFirstResponder(self)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { close() } else { super.keyDown(with: event) }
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

    private func app(_ index: Int) -> HomeAppId? { cells.indices.contains(index) ? cells[index].item.apps.first : nil }

    private func launch(_ index: Int) {
        guard let app = app(index) else { return }
        let cell = cells[index], frame = cell.layer.frame
        let place = cell.iconFrame.offsetBy(dx: panel.frame.minX + frame.minX, dy: panel.frame.minY + frame.minY)
        onLaunch(app, IconPlace(rect: place))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        guard panel.frame.contains(point) else { return close() }
        guard let index = index(at: point) else { return }
        press = (index, point)
        cells[index].press(true)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if carries { return onCarried(point, event.timestamp) }
        guard let press, let app = app(press.index), let id, hypot(point.x - press.start.x, point.y - press.start.y) > 8 else { return }
        if !panel.frame.contains(point) {
            cells[press.index].press(false)
            self.press = nil
            carries = true
            close()
            onCarry(id, app, point)
        } else if let target = index(at: point), target != press.index {
            cells[press.index].press(false)
            self.press = (target, press.start)
            catalog.edit { $0.moveInFolder(folderId: id, app: app, to: target) }
        }
    }

    override func mouseUp(with event: NSEvent) {
        if carries {
            carries = false
            return onDropped()
        }
        guard let press else { return }
        self.press = nil
        if cells.indices.contains(press.index) { cells[press.index].press(false) }
        let point = convert(event.locationInWindow, from: nil)
        if hypot(point.x - press.start.x, point.y - press.start.y) <= 8 { launch(press.index) }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let id, let index = index(at: convert(event.locationInWindow, from: nil)), let app = app(index) else { return }
        NSMenu.popUpContextMenu(HomeMenu.inFolder(app, id, catalog) { [weak self] in self?.launch(index) }, with: event, for: self)
    }
}
