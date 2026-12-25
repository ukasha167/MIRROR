import AppKit
import QuartzCore

/// An icon under the hand. There is one at most, and `endDrag` is the only way to its end.
struct IconDrag {
    /// Another icon under the hand. After a short rest the two become a folder. A drop before that goes to its place.
    struct Over {
        let key: String
        let since: Double
        let instead: HomeOrder
    }

    let item: HomeItem
    /// Home without the item. Every movement starts from it, so icons that gave way come back.
    let base: HomeOrder
    /// Home before the drag.
    let start: HomeOrder
    /// The item's place on the pages before.
    let origin: Int?
    /// Home as it would be after the drop. The item may be missing: then it goes to a free place.
    var order: HomeOrder
    var over: Over?
    /// The item that would become a folder with this one.
    var onto: String?
    let cell: HomeCell
    var point = CGPoint.zero
    /// When the hand reached the edge of the page.
    var edgeSince: Double?
    /// A hand that rests sends no events.
    var rest: DispatchWorkItem?
}

extension HomeView {
    /// Seconds at the edge until the page turns, and over an icon until it opens as a folder.
    private static let edgePause = 0.55, folderPause = 0.3

    private var shape: HomeShape { spots.layout.shape }

    func beginDrag(_ item: HomeItem, at point: CGPoint) {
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
        let now = catalog.order, isThere = now.find(item.key) != nil
        let base = if case .app(let app) = item { now.remove(app) } else { now.without(item.key) }
        // The empty place stays until the hand is somewhere else.
        let fixed = base.fixed(in: shape), seen = now.fixed(in: shape)
        drag = IconDrag(item: item, base: isThere ? seen.without(item.key) : fixed, start: isThere ? seen : fixed, origin: seen.slots[item.key], order: isThere ? seen : fixed, cell: cell)
        rebuild(moves: true)
        offerDrops(for: item)
        moveDrag(to: point, at: ProcessInfo.processInfo.systemUptime)
    }

    func moveDrag(to point: CGPoint, at time: Double) {
        guard var now = drag else { return }
        still { now.cell.layer.position = point }
        now.point = point
        let old = (now.order, now.onto)
        if !aimAtDrops(&now, at: point) {
            aim(&now, at: point, time)
            turnPage(&now, at: point, time)
        }
        now.rest?.cancel()
        now.rest = nil
        let waits = [now.onto == nil ? now.over.map { $0.since + Self.folderPause } : nil, now.edgeSince.map { $0 + Self.edgePause }].compactMap(\.self)
        if let next = waits.min() {
            let rest = DispatchWorkItem { [weak self] in
                guard let self, let drag else { return }
                moveDrag(to: drag.point, at: ProcessInfo.processInfo.systemUptime)
            }
            now.rest = rest
            DispatchQueue.main.asyncAfter(deadline: .now() + min(max(next - time, 0), 1) + 0.02, execute: rest)
        }
        drag = now
        if old != (now.order, now.onto) { rebuild(moves: true) }
    }

    /// Where the item would go.
    private func aim(_ now: inout IconDrag, at point: CGPoint, _ time: Double) {
        var (key, instead) = (String?.none, now.order)
        if spots.dock.insetBy(dx: 0, dy: -8 * zoom).contains(point) {
            let count = max(1, now.order.dock.count), width = spots.dockCell(count) * CGFloat(count)
            let hit = HomeCellGrid(columns: count, rows: 1, width: width, height: 1).at(x: point.x - (spots.dock.midX - width / 2), y: 0)
            switch homeDockTarget(shown: now.order.dock, dragged: now.item, index: hit.cell, across: hit.across) {
            case .insert(let spot): now.order = now.base.insert(now.item, at: spot) ?? now.order
            case .onto(let other): (key, instead) = (other, now.base.insert(now.item, at: HomeSpot(area: .dock, index: hit.cell)) ?? now.order)
            case .stay: break
            }
        } else if spots.grid.contains(point) {
            let hit = HomeCellGrid(columns: shape.columns, rows: shape.rows, width: spots.grid.width, height: spots.grid.height)
                .at(x: point.x - spots.grid.minX, y: spots.grid.maxY - point.y)
            let place = currentPage * shape.size + hit.cell, there = now.order.item(at: place, in: shape)
            if there?.key != now.item.key {
                let moved = now.base.putting(now.item, at: place, from: now.origin, in: shape)
                if let there, case .app = now.item, (0.25...0.75).contains(hit.across) { (key, instead) = (there.key, moved) } else { now.order = moved }
            }
        }
        if key != now.over?.key {
            now.over = key.map { IconDrag.Over(key: $0, since: time, instead: instead) }
            now.onto = nil
        }
        if let over = now.over, time - over.since >= Self.folderPause { now.onto = over.key }
    }

    private func turnPage(_ drag: inout IconDrag, at point: CGPoint, _ time: Double) {
        let edge = bounds.width * 0.07
        let step = point.x < edge ? -1 : point.x > bounds.width - edge ? 1 : 0
        let next = currentPage + step
        guard step != 0, (0..<pageCount).contains(next) else { return drag.edgeSince = nil }
        guard let since = drag.edgeSince else { return drag.edgeSince = time }
        guard time - since >= Self.edgePause else { return }
        drag.edgeSince = time
        turn(to: next)
    }

    /// `drops`: the item stays where it is now. Otherwise all is as before the drag.
    func endDrag(drops: Bool) {
        guard let now = drag else { return }
        now.rest?.cancel()
        drag = nil
        let target = drops ? dropBar.aimed : nil
        showDrops([])
        if target == .remove { vanish(now.cell) } else { now.cell.layer.removeFromSuperlayer() }
        if target == .remove {
            catalog.edit { _ in now.base.withoutEmptyPages(in: shape) }
        } else if drops, target == nil {
            var order = now.over?.instead ?? now.order
            if let onto = now.onto, case .app(let app) = now.item { order = now.order.without(now.item.key).joining(app, onto: onto) }
            if order.items.flatMap(\.apps).allSatisfy({ !now.item.apps.contains($0) }) {
                order = now.base.putting(now.item, at: now.base.freePlace(from: currentPage * shape.size, in: shape), in: shape)
            }
            order = order.withoutEmptyPages(in: shape)
            catalog.edit { _ in order }
        }
        rebuild(moves: true)
        let place = drops && target == nil ? gridPlaces[now.item.key].map { CGFloat($0 / shape.size) } : nil
        page.aim(place ?? min(page.target, CGFloat(pageCount - 1)))
        land(now)
        clock.run()
        if target == .uninstall, case .app(let app) = now.item { askToUninstall(app) }
    }

    /// The icon goes from the hand to its place. It is the one of Home already, so nothing can stay behind.
    private func land(_ drag: IconDrag) {
        guard let cell = cells[drag.item.key], !cell.isAway else { return }
        var start = drag.point
        if cell.layer.superlayer === pages {
            start.x += page.value * spots.grid.width - spots.grid.minX
            start.y -= spots.grid.minY
        }
        // Over its neighbours.
        cell.layer.superlayer?.addSublayer(cell.layer)
        cell.slide(from: start, scale: 1.12, moves: !reducesMotion())
    }
}
