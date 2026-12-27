import AppKit
import QuartzCore

/// Where the parts of Home are, in its own points from the lower left corner.
struct HomeSpots: Equatable {
    var layout = HomeLayout.forSize(width: 412, gridHeight: 620)
    var grid = CGRect.zero, dock = CGRect.zero, capsule = CGRect.zero
    var icon: CGFloat = 58
    var pageSize: Int { max(1, layout.pageSize) }

    var cell: CGSize { CGSize(width: grid.width / CGFloat(max(1, layout.columns)), height: grid.height / CGFloat(max(1, layout.rows))) }

    /// The middle of a place, from the lower left corner of the pages.
    func middle(_ index: Int) -> CGPoint {
        let (page, slot) = (index / pageSize, index % pageSize), cell = cell
        return CGPoint(x: CGFloat(page) * grid.width + (CGFloat(slot % layout.columns) + 0.5) * cell.width,
                       y: grid.height - (CGFloat(slot / layout.columns) + 0.5) * cell.height)
    }

    func dockCell(_ count: Int) -> CGFloat {
        // Up to four apps stand under the columns of the pages, as on an iPhone.
        min(grid.width / CGFloat(max(4, count)), 104 / 58 * icon)
    }

    func dockMiddle(_ index: Int, of count: Int) -> CGPoint {
        CGPoint(x: dock.midX + (CGFloat(index) - CGFloat(count - 1) / 2) * dockCell(count), y: dock.midY)
    }
}

extension HomeView {
    var order: HomeOrder { drag?.order ?? catalog.order }
    /// A carried icon can go to a new page.
    var pageCount: Int { drag.map { $0.base.grid.isEmpty ? 1 : $0.base.pageCount(in: spots.layout.shape) + 1 } ?? order.pageCount(in: spots.layout.shape) }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        still {
            for view in [scene, dockIcons, blurHost, veilHost, dropBar, hand] { view.frame = bounds }
            alert?.frame = bounds
            alert?.zoom = zoom
            dropBar.show(dropBar.drops, zoom: zoom, moves: false)
            wallpaper.frame = bounds
            blur.layer.frame = bounds
            veilBlur.layer.frame = bounds
            measure()
            capsule.zoom = zoom
            for glass in [dock, capsule.glass, list.fieldGlass, folder.panel] {
                glass.zoom = zoom
                // It shows what lies behind it, which is something else in a window of another size. AppKit lays out a view
                // again when it gets another size, and not when it only moves: in a wide window the dock keeps its size.
                glass.needsLayout = true
            }
            capsule.frame = spots.capsule
            dock.frame = spots.dock
            dock.corner = min(max(phoneCorner - spots.dock.minY, spots.icon * 0.3), spots.dock.height / 2)
            grid.frame = spots.grid
            pages.anchorPoint = .zero
            pages.bounds = CGRect(origin: .zero, size: spots.grid.size)
            list.frame = bounds
            list.set(zoom: zoom, top: bars.top * zoom, bottom: bars.bottom * zoom, columns: spots.layout.columns, icon: spots.icon)
            folder.frame = bounds
            folder.set(zoom: zoom, columns: spots.layout.folderColumns, icon: spots.icon)
        }
        page.set(min(page.target.rounded(), CGFloat(pageCount - 1)))
        rebuild()
    }

    /// As on an iPhone (see `IPhoneShape`). A window for a tablet has wider edges.
    private func measure() {
        func points(_ dp: CGFloat) -> CGFloat { (dp * zoom).rounded() }
        let width = bounds.width / max(zoom, 0.25), inset = points(IPhoneShape.dockInset)
        spots.icon = points(HomeLayout.forSize(width: width, gridHeight: 0).iconSize)
        let dockWidth = min(bounds.width - 2 * inset, 560 * zoom)
        spots.dock = CGRect(x: ((bounds.width - dockWidth) / 2).rounded(), y: inset, width: dockWidth, height: points(IPhoneShape.dockHeight))
        let pill = capsule.size(at: zoom)
        spots.capsule = CGRect(x: ((bounds.width - pill.width) / 2).rounded(), y: spots.dock.maxY + points(IPhoneShape.searchGap), width: pill.width, height: pill.height)
        let low = spots.capsule.maxY + points(8), high = bounds.height - points(max(IPhoneShape.gridTop, bars.top + 8))
        let edge = points(width >= 840 ? 48 : IPhoneShape.gridEdge)
        spots.layout = HomeLayout.forSize(width: width, gridHeight: (high - low) / max(zoom, 0.25))
        // Rows do not drift apart in a high window. The rest stays free above Search.
        let height = max(40, min(high - low, CGFloat(spots.layout.rows) * IPhoneShape.row * zoom))
        spots.grid = CGRect(x: edge, y: high - height, width: max(40, bounds.width - 2 * edge), height: height)
    }

    /// Makes the cells for the order as it is now. `moves`: they go to their new places instead of jumping there.
    func rebuild(moves: Bool = false) {
        guard bounds.width > 0 else { return }
        let order = order
        var next: [String: HomeCell] = [:]
        let places = order.places(in: spots.layout.shape)
        gridPlaces = Dictionary(zip(order.grid.map(\.key), places), uniquingKeysWith: { first, _ in first })
        still {
            for (index, item) in zip(places, order.grid) {
                let cell = cell(item, in: pages, name: true, size: spots.cell)
                cell.slide(to: spots.middle(index), moves: moves && !reducesMotion())
                next[item.key] = cell
            }
            for (index, item) in order.dock.enumerated() {
                let size = CGSize(width: spots.dockCell(order.dock.count), height: spots.dock.height)
                let cell = cell(item, in: dockIcons.layer, name: false, size: size)
                cell.slide(to: spots.dockMiddle(index, of: order.dock.count), moves: moves && !reducesMotion())
                next[item.key] = cell
            }
            for (key, cell) in cells where next[key] !== cell { cell.layer.removeFromSuperlayer() }
            cells = next
            for (key, cell) in cells {
                cell.isAway = key == awayApp?.key || key == drag?.item.key
                // Its name goes with it.
                cell.layer.opacity = key == drag?.item.key ? 0 : 1
                cell.invite(key == drag?.onto)
            }
            place()
        }
        showSelection()
        drawingChanged()
    }

    private func cell(_ item: HomeItem, in parent: CALayer?, name: Bool, size: CGSize) -> HomeCell {
        let cell = cells[item.key] ?? HomeCell(item)
        if cell.layer.superlayer !== parent { parent?.addSublayer(cell.layer) }
        let style = HomeCell.Style(size: size, icon: spots.icon, zoom: zoom, scale: window?.backingScaleFactor ?? 2, showsName: name,
                                   isOnLight: name && backdrop?.isDark == false)
        cell.show(item, style, catalog: catalog, art: art)
        return cell
    }

    /// The new icon of one app.
    func show(_ app: HomeAppId) {
        for cell in cells.values where cell.item.apps.contains(app) {
            guard let style = cell.style else { continue }
            still { cell.show(cell.item, style, catalog: catalog, art: art) }
        }
        drawingChanged()
    }

    /// In this view, on the page that shows.
    func frame(of cell: HomeCell) -> CGRect {
        let size = cell.layer.bounds.size, middle = cell.layer.position
        let inGrid = cell.layer.superlayer === pages
        let x = inGrid ? spots.grid.minX - page.value * spots.grid.width : 0, y = inGrid ? spots.grid.minY : 0
        return CGRect(x: x + middle.x - size.width / 2, y: y + middle.y - size.height / 2, width: size.width, height: size.height)
    }

    func item(at point: CGPoint) -> HomeItem? {
        let area = spots.dock.contains(point) || spots.grid.contains(point)
        guard area else { return nil }
        return cells.values.first { frame(of: $0).contains(point) && !$0.isAway }?.item
    }
}
