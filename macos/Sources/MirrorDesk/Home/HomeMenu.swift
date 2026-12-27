import AppKit

/// The menus of a right click on Home and in the app list.
@MainActor
enum HomeMenu {
    @MainActor private final class Item: NSMenuItem {
        private let run: @MainActor () -> Void

        init(_ title: String, _ run: @escaping @MainActor () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(act), keyEquivalent: "")
            target = self
        }

        required init(coder: NSCoder) { fatalError("not used") }
        @objc private func act() { run() }
        var command: PressElement.Action { .init(name: title, run: run) }
    }

    /// The same commands for VoiceOver, without Open: that is a press.
    static func actions(of menu: NSMenu) -> [PressElement.Action] { menu.items.dropFirst().compactMap { ($0 as? Item)?.command } }

    static func onHome(_ item: HomeItem, _ catalog: HomeCatalog, open: @escaping @MainActor () -> Void,
                       uninstall: @escaping @MainActor (HomeAppId) -> Void) -> NSMenu {
        let menu = NSMenu(), inDock = catalog.order.spotOf(item.key)?.area == .dock
        menu.addItem(Item(words("Open"), open))
        menu.addItem(.separator())
        if !inDock, catalog.order.dock.count < HomeOrder.dockSize {
            menu.addItem(Item(words("Add to Dock")) { catalog.edit { $0.move(item.key, to: HomeSpot(area: .dock, index: HomeOrder.dockSize)) } })
        }
        switch item {
        case .app(let app):
            menu.addItem(Item(inDock ? words("Remove from Dock") : words("Remove from Home")) { catalog.edit { $0.remove(app) } })
            // The same as a drag onto the next icon.
            if let next = catalog.order.next(after: item) {
                menu.addItem(Item(title(joining: next, catalog)) { catalog.edit { $0.combine(draggedKey: item.key, ontoKey: next.key) } })
            }
            menu.addItem(Item(words("Uninstall...")) { uninstall(app) })
        case .folder(let folder): menu.addItem(Item(words("Remove Folder")) { catalog.edit { $0.removeFolder(folderId: folder.id) } })
        }
        return menu
    }

    private static func title(joining next: HomeItem, _ catalog: HomeCatalog) -> String {
        switch next {
        case .app(let app): words("Make Folder with \(catalog.info(for: app)?.label ?? app.packageName)")
        case .folder(let folder): words("Add to Folder \(folder.name.isEmpty ? words("Folder") : folder.name)")
        }
    }

    static func inList(_ app: HomeAppId, _ catalog: HomeCatalog, open: @escaping @MainActor () -> Void,
                       uninstall: @escaping @MainActor (HomeAppId) -> Void) -> NSMenu {
        let menu = NSMenu(), place = catalog.order.locationOf(app)
        menu.addItem(Item(words("Open"), open))
        menu.addItem(.separator())
        if place == nil {
            menu.addItem(Item(words("Add to Home")) { catalog.edit { $0.add(app, to: HomeSpot(area: .grid, index: $0.grid.count)) } })
        }
        if place?.area != .dock, catalog.order.dock.count < HomeOrder.dockSize {
            menu.addItem(Item(words("Add to Dock")) { catalog.edit { $0.add(app, to: HomeSpot(area: .dock, index: HomeOrder.dockSize)) } })
        }
        if let place {
            menu.addItem(Item(place.area == .dock ? words("Remove from Dock") : words("Remove from Home")) { catalog.edit { $0.remove(app) } })
        }
        menu.addItem(Item(words("Uninstall...")) { uninstall(app) })
        return menu
    }

    static func inFolder(_ app: HomeAppId, _ folder: Int, _ catalog: HomeCatalog, open: @escaping @MainActor () -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(Item(words("Open"), open))
        menu.addItem(.separator())
        menu.addItem(Item(words("Take Out of Folder")) { catalog.edit { $0.takeOut(folderId: folder, app: app) } })
        menu.addItem(Item(words("Remove from Home")) { catalog.edit { $0.remove(app) } })
        return menu
    }
}

private extension HomeOrder {
    /// The item behind this one in its own list. For the last one, the item before it.
    func next(after item: HomeItem) -> HomeItem? {
        guard let spot = spotOf(item.key) else { return nil }
        let items = list(spot.area)
        return items.indices.contains(spot.index + 1) ? items[spot.index + 1] : spot.index > 0 ? items[spot.index - 1] : nil
    }
}
