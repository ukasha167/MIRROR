import Foundation

/// Every edit the user can make to `HomeOrder`, ported from `HomeEdits.kt`. An edit that cannot apply
/// returns the same order unchanged.
extension HomeOrder {
    static let folderNameLimit = 40

    func move(_ key: String, to spot: HomeSpot) -> HomeOrder {
        guard let item = find(key) else { return self }
        return without(key).insert(item, at: spot) ?? self
    }

    /// Adds an app from the app list onto Home, or moves it from its current spot.
    func add(_ app: HomeAppId, to spot: HomeSpot) -> HomeOrder {
        remove(app).insert(.app(app), at: spot) ?? self
    }

    /// Removes the app from Home; it stays in the app list.
    func remove(_ app: HomeAppId) -> HomeOrder {
        mapItems { item in
            switch item {
            case .app(let id): return id == app ? nil : item
            case .folder(var folder):
                folder.apps.removeAll { $0 == app }
                return .folder(folder)
            }
        }.normalized()
    }

    /// Moves an item along its own list, for keyboard and accessibility actions.
    func nudge(_ key: String, by delta: Int) -> HomeOrder {
        guard let spot = spotOf(key) else { return self }
        let items = list(spot.area)
        guard !items.isEmpty else { return self }
        let target = min(max(spot.index + delta, 0), items.count - 1)
        return move(key, to: HomeSpot(area: spot.area, index: target))
    }

    /// Drops an app onto another app (making a folder) or onto a folder (adding it).
    func combine(draggedKey: String, ontoKey: String, folderName: String = "") -> HomeOrder {
        guard case .app(let dragged) = find(draggedKey), draggedKey != ontoKey, find(ontoKey) != nil else { return self }
        return without(draggedKey).joining(dragged, onto: ontoKey, folderName: folderName)
    }

    /// The same for an app that is not on Home.
    func joining(_ dragged: HomeAppId, onto ontoKey: String, folderName: String = "") -> HomeOrder {
        let nextId = items.compactMap { if case .folder(let f) = $0 { f.id } else { nil } }.max().map { $0 + 1 } ?? 1
        return mapItems { item in
            guard item.key == ontoKey else { return item }
            switch item {
            case .folder(var folder):
                folder.apps.append(dragged)
                return .folder(folder)
            case .app(let existing):
                return .folder(HomeFolder(id: nextId, name: Self.cleanFolderName(folderName), apps: [existing, dragged]))
            }
        }.normalized()
    }

    /// Takes an app out of a folder and places it at `to`, or right after the folder.
    func takeOut(folderId: Int, app: HomeAppId, to spot: HomeSpot? = nil) -> HomeOrder {
        guard let folder = folder(folderId), folder.apps.contains(app), let place = spotOf(folder.key) else { return self }
        let rest = mapItems { item in
            guard item.key == folder.key, case .folder(var updated) = item else { return item }
            updated.apps.removeAll { $0 == app }
            return .folder(updated)
        }.normalized()
        let after = HomeSpot(area: place.area, index: place.index + 1)
        return rest.insert(.app(app), at: spot ?? after)
            ?? rest.insert(.app(app), at: HomeSpot(area: .grid, index: 0))
            ?? self
    }

    func moveInFolder(folderId: Int, app: HomeAppId, to index: Int) -> HomeOrder {
        guard var folder = folder(folderId), folder.apps.contains(app) else { return self }
        folder.apps.removeAll { $0 == app }
        folder.apps.insert(app, at: min(max(index, 0), folder.apps.count))
        return replace(folder)
    }

    func renameFolder(folderId: Int, name: String) -> HomeOrder {
        guard var folder = folder(folderId) else { return self }
        folder.name = Self.cleanFolderName(name)
        return replace(folder)
    }

    /// Removes the folder; its apps take its place, overflowing from the dock into the grid if needed.
    func removeFolder(folderId: Int) -> HomeOrder {
        guard let folder = folder(folderId) else { return self }
        func expand(_ list: [HomeItem]) -> [HomeItem] {
            list.flatMap { $0.key == folder.key ? folder.apps.map(HomeItem.app) : [$0] }
        }
        var next = self
        (next.dock, next.grid) = (expand(dock), expand(grid))
        next.slots[folder.key] = nil
        if let first = folder.apps.first { next.slots[HomeItem.app(first).key] = slots[folder.key] }
        return next.normalized()
    }

    /// One line, no control characters, at most `folderNameLimit` characters.
    static func cleanFolderName(_ name: String) -> String {
        let singleLine = String(name.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : Character($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard singleLine.count > folderNameLimit else { return singleLine }
        return String(singleLine.prefix(folderNameLimit)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func replace(_ folder: HomeFolder) -> HomeOrder {
        mapItems { $0.key == folder.key ? .folder(folder) : $0 }
    }

    func without(_ key: String) -> HomeOrder {
        mapItems { $0.key == key ? nil : $0 }
    }

    /// Nil when the dock is full.
    func insert(_ item: HomeItem, at spot: HomeSpot) -> HomeOrder? {
        var target = list(spot.area)
        target.insert(item, at: min(max(spot.index, 0), target.count))
        var next = self
        next.slots[item.key] = nil
        switch spot.area {
        case .grid: next.grid = target
        case .dock where target.count <= Self.dockSize: next.dock = target
        case .dock, .folder: return nil
        }
        return next
    }
}
