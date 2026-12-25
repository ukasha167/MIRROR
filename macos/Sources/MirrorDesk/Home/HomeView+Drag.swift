import AppKit
import QuartzCore

/// An icon under the hand. There is one at most, and `endDrag` is the only way to its end.
struct IconDrag {
    var item: HomeItem
    /// Home as it would be after the drop.
    var order: HomeOrder
    /// The item that would become a folder with this one.
    var onto: String?
    let cell: HomeCell
    /// When the hand reached the edge of the page.
    var edgeSince: Double?
}

extension HomeView {
    /// Seconds at the edge until the page turns.
    private static let edgePause = 0.55

    /// `order`: Home with the item in it, as for an app that comes out of the app list.
    func beginDrag(_ item: HomeItem, order: HomeOrder, at point: CGPoint) {
        endDrag(drops: false)
        let cell = HomeCell(item)
        let side = spots.icon + 8
        cell.show(item, HomeCell.Style(size: CGSize(width: side, height: side), icon: spots.icon, zoom: zoom,
                                       scale: window?.backingScaleFactor ?? 2, showsName: false), catalog: catalog, art: art)
        still {
            hand.layer?.addSublayer(cell.layer)
            cell.layer.position = point
            cell.layer.transform = CATransform3DMakeScale(1.12, 1.12, 1)
            cell.layer.shadowOpacity = 0.35
            cell.layer.shadowRadius = 12
        }
        drag = IconDrag(item: item, order: order, cell: cell)
        rebuild(moves: true)
        moveDrag(to: point, at: ProcessInfo.processInfo.systemUptime)
    }

    func moveDrag(to point: CGPoint, at time: Double) {
        guard var now = drag else { return }
        still { now.cell.layer.position = point }
        let old = (now.order, now.onto)
        switch target(for: now, at: point) {
        case .insert(let spot): (now.onto, now.order) = (nil, now.order.move(now.item.key, to: spot))
        case .onto(let key): now.onto = key
        case .stay: now.onto = nil
        }
        turnPage(&now, at: point, time)
        drag = now
        if old != (now.order, now.onto) { rebuild(moves: true) }
    }

    private func target(for drag: IconDrag, at point: CGPoint) -> HomeDropTarget {
        if spots.dock.insetBy(dx: 0, dy: -8 * zoom).contains(point) {
            let count = max(1, drag.order.dock.count), width = spots.dockCell(count) * CGFloat(count)
            let hit = HomeCellGrid(columns: count, rows: 1, width: width, height: 1).at(x: point.x - (spots.dock.midX - width / 2), y: 0)
            return homeDropTarget(area: .dock, shown: drag.order.dock, dragged: drag.item, index: hit.cell, across: hit.across)
        }
        guard spots.grid.contains(point) else { return .stay }
        let hit = HomeCellGrid(columns: spots.layout.columns, rows: spots.layout.rows, width: spots.grid.width, height: spots.grid.height)
            .at(x: point.x - spots.grid.minX, y: spots.grid.maxY - point.y)
        return homeDropTarget(area: .grid, shown: drag.order.grid, dragged: drag.item, index: currentPage * spots.pageSize + hit.cell, across: hit.across)
    }

    private func turnPage(_ drag: inout IconDrag, at point: CGPoint, _ time: Double) {
        let edge = bounds.width * 0.07
        let step = point.x < edge ? -1 : point.x > bounds.width - edge ? 1 : 0
        let next = currentPage + step
        guard step != 0, (0..<pageCount).contains(next) else { return drag.edgeSince = nil }
        guard let since = drag.edgeSince else { return drag.edgeSince = time }
        guard time - since > Self.edgePause else { return }
        drag.edgeSince = time
        turn(to: next)
    }

    /// `drops`: the item stays where it is now. Otherwise all is as before the drag.
    func endDrag(drops: Bool) {
        guard let now = drag else { return }
        drag = nil
        now.cell.layer.removeFromSuperlayer()
        if drops {
            let order = now.onto.map { now.order.combine(draggedKey: now.item.key, ontoKey: $0) } ?? now.order
            catalog.edit { _ in order }
        }
        rebuild(moves: true)
        page.aim(min(page.target, CGFloat(pageCount - 1)))
        clock.run()
    }
}
