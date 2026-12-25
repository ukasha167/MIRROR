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
    }

    static func onHome(_ item: HomeItem, _ catalog: HomeCatalog, open: @escaping @MainActor () -> Void) -> NSMenu {
        let menu = NSMenu(), inDock = catalog.order.spotOf(item.key)?.area == .dock
        menu.addItem(Item("Open", open))
        menu.addItem(.separator())
        if !inDock, catalog.order.dock.count < HomeOrder.dockSize {
            menu.addItem(Item("Add to Dock") { catalog.edit { $0.move(item.key, to: HomeSpot(area: .dock, index: HomeOrder.dockSize)) } })
        }
        switch item {
        case .app(let app): menu.addItem(Item(inDock ? "Remove from Dock" : "Remove from Home") { catalog.edit { $0.remove(app) } })
        case .folder(let folder): menu.addItem(Item("Remove Folder") { catalog.edit { $0.removeFolder(folderId: folder.id) } })
        }
        return menu
    }

    static func inList(_ app: HomeAppId, _ catalog: HomeCatalog, open: @escaping @MainActor () -> Void) -> NSMenu {
        let menu = NSMenu(), place = catalog.order.locationOf(app)
        menu.addItem(Item("Open", open))
        menu.addItem(.separator())
        if place == nil {
            menu.addItem(Item("Add to Home") { catalog.edit { $0.add(app, to: HomeSpot(area: .grid, index: $0.grid.count)) } })
        }
        if place?.area != .dock, catalog.order.dock.count < HomeOrder.dockSize {
            menu.addItem(Item("Add to Dock") { catalog.edit { $0.add(app, to: HomeSpot(area: .dock, index: HomeOrder.dockSize)) } })
        }
        if let place {
            menu.addItem(Item(place.area == .dock ? "Remove from Dock" : "Remove from Home") { catalog.edit { $0.remove(app) } })
        }
        return menu
    }

    static func inFolder(_ app: HomeAppId, _ folder: Int, _ catalog: HomeCatalog, open: @escaping @MainActor () -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(Item("Open", open))
        menu.addItem(.separator())
        menu.addItem(Item("Take Out of Folder") { catalog.edit { $0.takeOut(folderId: folder, app: app) } })
        menu.addItem(Item("Remove from Home") { catalog.edit { $0.remove(app) } })
        return menu
    }
}
