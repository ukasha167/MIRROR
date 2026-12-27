import AppKit

/// Home without a mouse. Left and right turn the page, up opens the app list, letters search. Tab or down chooses an icon:
/// then the arrows go from icon to icon, Return opens, Option and an arrow move the icon, Control-Return has its menu.
extension HomeView {
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        if modifiers == .option, let direction = HomeFocus.direction(event.keyCode), selected != nil { return moveSelected(direction) }
        guard modifiers.isEmpty else { return super.keyDown(with: event) }
        if selected != nil, let direction = HomeFocus.direction(event.keyCode) { return select(direction) }
        switch event.keyCode {
        case 48: selectNext(event.modifierFlags.contains(.shift) ? -1 : 1)
        case 36, 76, 49: if !event.isARepeat, let item = selected.flatMap(catalog.order.find) { open(item) }
        case 123, 116: turn(to: currentPage - 1)
        case 124, 121: turn(to: currentPage + 1)
        case 125: selectNext(1)
        case 126: openList()
        case 53: if selected != nil, !hasOverlay { select(nil) } else { closeOverlays() }
        default:
            guard let text = event.characters, let first = text.unicodeScalars.first, CharacterSet.alphanumerics.contains(first) else { return }
            openList(typing: text)
        }
    }

    /// Of the icons that can be seen: the ones of this page and the dock.
    var seenPlaces: [String: CGRect] {
        let target = CGFloat(currentPage) - page.value
        return cells.compactMapValues { cell in
            guard !cell.isAway else { return nil }
            var frame = frame(of: cell)
            guard cell.layer.superlayer === pages else { return frame }
            // The page may still turn.
            frame.origin.x -= target * spots.grid.width
            return spots.grid.contains(CGPoint(x: frame.midX, y: frame.midY)) ? frame : nil
        }
    }

    func select(_ key: String?) {
        selected = key
        showSelection()
        if let item = key.flatMap(catalog.order.find) { announce(name(of: item)) }
        NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
    }

    func showSelection() {
        if let selected, cells[selected] == nil { self.selected = nil }
        still { for (key, cell) in cells where cell.isSelected != (key == selected) { cell.isSelected = key == selected } }
    }

    private func selectNext(_ step: Int) {
        let keys = HomeFocus.inOrder(seenPlaces)
        guard !keys.isEmpty else { return }
        guard let index = selected.flatMap(keys.firstIndex) else { return select(step > 0 ? keys.first : keys.last) }
        select(keys[(index + step + keys.count) % keys.count])
    }

    private func select(_ direction: HomeFocus.Direction) {
        let places = seenPlaces
        guard let start = selected.flatMap({ places[$0] }) else { return selectNext(1) }
        if let next = HomeFocus.next(from: start, direction, among: places) { return select(next) }
        // At the edge of the page.
        let isInGrid = selected.flatMap { gridPlaces[$0] } != nil, step = direction == .left ? -1 : 1
        switch direction {
        case .up: openList()
        case .left, .right:
            guard isInGrid, (0..<pageCount).contains(currentPage + step) else { return }
            turn(to: currentPage + step)
            let row = seenPlaces.filter { gridPlaces[$0.key] != nil }
            // The nearest icon as one comes in from the other side.
            let from = start.offsetBy(dx: CGFloat(-step) * spots.grid.width, dy: 0)
            select(HomeFocus.next(from: from, direction, among: row) ?? HomeFocus.inOrder(row).first)
        case .down: break
        }
    }

    // MARK: - Moving an icon

    func moveSelected(_ direction: HomeFocus.Direction) {
        guard let selected, let item = catalog.order.find(selected) else { return }
        move(item, direction)
    }

    /// One place further, also to the next page, and between the dock and the pages.
    func move(_ item: HomeItem, _ direction: HomeFocus.Direction) {
        let shape = spots.layout.shape, order = catalog.order.fixed(in: shape), key = item.key
        guard let place = order.place(of: key, in: shape) else {
            // In the dock.
            switch direction {
            case .left, .right: catalog.edit { $0.nudge(key, by: direction == .left ? -1 : 1) }
            case .up:
                let base = order.without(key), free = base.freePlace(from: currentPage * shape.size, in: shape)
                catalog.edit { _ in base.putting(item, at: free, in: shape) }
            case .down: return
            }
            return finishMove(key)
        }
        let step = switch direction {
        case .left: -1
        case .right: 1
        case .up: -shape.columns
        case .down: shape.columns
        }
        let isLastRow = place % shape.size / shape.columns == shape.rows - 1
        if direction == .down, isLastRow {
            guard order.dock.count < HomeOrder.dockSize else { return say(words("The dock is full. Remove an app from it first.")) }
            catalog.edit { $0.move(key, to: HomeSpot(area: .dock, index: place % shape.columns)) }
        } else {
            guard place + step >= 0, direction != .up || place % shape.size >= shape.columns else { return }
            catalog.edit { _ in order.without(key).putting(item, at: place + step, from: place, in: shape) }
        }
        finishMove(key)
    }

    private func finishMove(_ key: String) {
        guard selected == key || selected == nil else { return }
        if let place = gridPlaces[key], place / spots.pageSize != currentPage { turn(to: place / spots.pageSize) }
        showSelection()
    }

    // MARK: - The menu

    /// Control-Return, and VoiceOver's own key for a menu.
    override func showContextMenuForSelection(_ sender: Any?) {
        guard let item = selected.flatMap(catalog.order.find), let place = seenPlaces[item.key] else { return }
        menu(for: item).popUp(positioning: nil, at: CGPoint(x: place.midX, y: place.midY), in: self)
    }
}
