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
    var pageCount: Int { HomeLayout.pages(of: order.grid, pageSize: spots.pageSize).count }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        still {
            for view in [scene, dockIcons, blurHost, hand] { view.frame = bounds }
            wallpaper.frame = bounds
            blur.layer.frame = bounds
            measure()
            capsule.zoom = zoom
            capsule.frame = spots.capsule
            dock.frame = spots.dock
            dock.corner = min(max(phoneCorner - spots.dock.minX, spots.icon * 0.3), spots.dock.height / 2)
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

    private func measure() {
        let width = bounds.width / max(zoom, 0.25)
        let side = (bounds.width * 0.035).rounded()
        let icon = (HomeLayout.forSize(width: width, gridHeight: 0).iconSize * zoom).rounded()
        spots.icon = icon
        let height = (icon + 30 * zoom).rounded()
        // The strip of the bar stays free under the dock.
        let bottom = max((bars.bottom * zoom).rounded(), side)
        let dockWidth = min(bounds.width - 2 * side, 560 * zoom)
        spots.dock = CGRect(x: ((bounds.width - dockWidth) / 2).rounded(), y: bottom, width: dockWidth, height: height)
        let pill = capsule.size(at: zoom)
        spots.capsule = CGRect(x: ((bounds.width - pill.width) / 2).rounded(), y: spots.dock.maxY + (12 * zoom).rounded(), width: pill.width, height: pill.height)
        let low = spots.capsule.maxY + (8 * zoom).rounded(), high = bounds.height - ((bars.top + 8) * zoom).rounded()
        let edge = width >= 840 ? 48 * zoom : side
        spots.grid = CGRect(x: edge, y: low, width: max(40, bounds.width - 2 * edge), height: max(40, high - low))
        spots.layout = HomeLayout.forSize(width: width, gridHeight: spots.grid.height / max(zoom, 0.25))
    }

    /// Makes the cells for the order as it is now. `moves`: they go to their new places instead of jumping there.
    func rebuild(moves: Bool = false) {
        guard bounds.width > 0 else { return }
        let order = order
        var next: [String: HomeCell] = [:]
        still {
            for (index, item) in order.grid.enumerated() {
                let cell = cell(item, in: pages, name: true, size: spots.cell)
                move(cell, to: spots.middle(index), moves)
                next[item.key] = cell
            }
            for (index, item) in order.dock.enumerated() {
                let size = CGSize(width: spots.dockCell(order.dock.count), height: spots.dock.height)
                let cell = cell(item, in: dockIcons.layer, name: false, size: size)
                move(cell, to: spots.dockMiddle(index, of: order.dock.count), moves)
                next[item.key] = cell
            }
            for (key, cell) in cells where next[key] !== cell { cell.layer.removeFromSuperlayer() }
            cells = next
            for (key, cell) in cells {
                cell.isAway = key == awayApp?.key || key == drag?.item.key
                cell.invite(key == drag?.onto)
            }
            place()
        }
        blur.isStale = true
    }

    private func cell(_ item: HomeItem, in parent: CALayer?, name: Bool, size: CGSize) -> HomeCell {
        let cell = cells[item.key] ?? HomeCell(item)
        if cell.layer.superlayer !== parent { parent?.addSublayer(cell.layer) }
        let style = HomeCell.Style(size: size, icon: spots.icon, zoom: zoom, scale: window?.backingScaleFactor ?? 2, showsName: name,
                                   isOnLight: name && backdrop?.isDark == false)
        cell.show(item, style, catalog: catalog, art: art)
        return cell
    }

    private func move(_ cell: HomeCell, to place: CGPoint, _ moves: Bool) {
        let old = cell.layer.presentation()?.position ?? cell.layer.position
        cell.layer.position = place
        guard moves, !reducesMotion(), old != place, cell.layer.superlayer != nil else { return }
        let spring = CASpringAnimation(perceptualDuration: 0.32, bounce: 0.12)
        spring.keyPath = "position"
        (spring.fromValue, spring.toValue) = (old, place)
        cell.layer.add(spring, forKey: "move")
    }

    /// The new icon of one app.
    func show(_ app: HomeAppId) {
        for cell in cells.values where cell.item.apps.contains(app) {
            guard let style = cell.style else { continue }
            still { cell.show(cell.item, style, catalog: catalog, art: art) }
        }
        blur.isStale = true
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
