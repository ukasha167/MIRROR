import Foundation

/// One launchable app of one Android profile. `component` is "package/class", `profile` is Android's user id.
struct HomeAppId: Codable, Hashable, Sendable {
    var component: String
    var profile: UInt32

    var packageName: String {
        guard let slash = component.firstIndex(of: "/") else { return component }
        return String(component[..<slash])
    }

    var className: String {
        guard let slash = component.firstIndex(of: "/") else { return "" }
        return String(component[component.index(after: slash)...])
    }

    var key: String { "app:\(profile):\(component)" }
}

/// Metadata kept on the Mac so Home draws immediately before the phone answers.
struct HomeAppInfo: Codable, Equatable, Sendable {
    var id: HomeAppId
    var label: String
    var iconHash: UInt32
    /// ARGB start colour sampled from the app icon background, or 0 when unknown.
    var startColor: UInt32 = 0
    var paused: Bool = false
    var isWork: Bool = false
}

struct HomeFolder: Equatable, Hashable, Sendable {
    var id: Int
    var name: String
    var apps: [HomeAppId]

    var key: String { "folder:\(id)" }
}

/// Something with a place on Home: an app or a folder.
enum HomeItem: Equatable, Hashable, Sendable {
    case app(HomeAppId)
    case folder(HomeFolder)

    var key: String {
        switch self {
        case .app(let id): id.key
        case .folder(let folder): folder.key
        }
    }

    var apps: [HomeAppId] {
        switch self {
        case .app(let id): [id]
        case .folder(let folder): folder.apps
        }
    }
}

enum HomeArea: Equatable, Hashable, Sendable {
    case grid, dock, folder
}

/// A place in a list, counted as if the item moving there was already taken out.
struct HomeSpot: Equatable, Hashable, Sendable {
    var area: HomeArea
    var index: Int
}

/// Where an app lives on Home, for morphing an opening or closing app into its icon or folder.
struct HomeLocation: Equatable, Sendable {
    var area: HomeArea
    /// Index in `dock` or `grid` of the top-level item (either the app itself or its folder).
    var itemIndex: Int
    /// Key of the top-level item on Home.
    var itemKey: String
    /// Non-nil when the app lives inside a folder.
    var folderId: Int?
}

/// The user's Home. `grid` holds the items of all pages in reading order, and `slots` the places that the user gave them
/// (see HomeGrid.swift).
struct HomeOrder: Equatable, Sendable {
    static let dockSize = 5

    var dock: [HomeItem] = []
    var grid: [HomeItem] = []
    /// By the key of the item. An item without one goes to the first free place.
    var slots: [String: Int] = [:]
    /// The shape of the page that `slots` are for. Nil: the user has moved nothing yet.
    var shape: HomeShape?

    var items: [HomeItem] { dock + grid }

    func find(_ key: String) -> HomeItem? { items.first { $0.key == key } }

    func folder(_ id: Int) -> HomeFolder? {
        for item in items {
            if case .folder(let folder) = item, folder.id == id { return folder }
        }
        return nil
    }

    func list(_ area: HomeArea) -> [HomeItem] {
        switch area {
        case .grid: grid
        case .dock: dock
        case .folder: []
        }
    }

    func spotOf(_ key: String) -> HomeSpot? {
        for area in [HomeArea.dock, .grid] {
            if let index = list(area).firstIndex(where: { $0.key == key }) {
                return HomeSpot(area: area, index: index)
            }
        }
        return nil
    }

    /// Finds the exact app on Home (dock first, then grid, including inside folders).
    func locationOf(_ app: HomeAppId) -> HomeLocation? {
        for area in [HomeArea.dock, .grid] {
            for (index, item) in list(area).enumerated() {
                switch item {
                case .app(let id) where id == app:
                    return HomeLocation(area: area, itemIndex: index, itemKey: item.key, folderId: nil)
                case .folder(let folder) where folder.apps.contains(app):
                    return HomeLocation(area: area, itemIndex: index, itemKey: item.key, folderId: folder.id)
                default:
                    break
                }
            }
        }
        return nil
    }

    /// Finds the first item on Home matching `packageName` (dock first, then grid).
    func locationOf(package: String) -> HomeLocation? {
        for area in [HomeArea.dock, .grid] {
            for (index, item) in list(area).enumerated() {
                switch item {
                case .app(let id) where id.packageName == package:
                    return HomeLocation(area: area, itemIndex: index, itemKey: item.key, folderId: nil)
                case .folder(let folder) where folder.apps.contains(where: { $0.packageName == package }):
                    return HomeLocation(area: area, itemIndex: index, itemKey: item.key, folderId: folder.id)
                default:
                    break
                }
            }
        }
        return nil
    }

    func mapItems(_ change: (HomeItem) -> HomeItem?) -> HomeOrder {
        var next = self
        (next.dock, next.grid, next.slots) = (dock.compactMap(change), [], [:])
        for item in grid {
            guard let new = change(item) else { continue }
            next.grid.append(new)
            next.slots[new.key] = slots[item.key]
        }
        return next
    }

    /// Makes any order legal: each app appears once, a folder holds at least two apps, folder numbers differ,
    /// and items beyond `dockSize` move to the front of the grid.
    func normalized() -> HomeOrder {
        var seenApps = Set<HomeAppId>()
        var seenFolders = Set<Int>()
        var nextId = items.compactMap { if case .folder(let f) = $0 { f.id } else { nil } }.max().map { $0 + 1 } ?? 1
        var clean = mapItems { item in
            let apps = item.apps.filter { seenApps.insert($0).inserted }
            if apps.isEmpty { return nil }
            switch item {
            case .app:
                return .app(apps[0])
            case .folder(var folder):
                if apps.count == 1 { return .app(apps[0]) }
                if !seenFolders.insert(folder.id).inserted {
                    folder.id = nextId
                    nextId += 1
                    seenFolders.insert(folder.id)
                }
                folder.apps = apps
                return .folder(folder)
            }
        }
        let dockOverflow = clean.dock.count > Self.dockSize ? Array(clean.dock.dropFirst(Self.dockSize)) : []
        (clean.dock, clean.grid) = (Array(clean.dock.prefix(Self.dockSize)), dockOverflow + clean.grid)
        return clean
    }

    /// Reconciles the saved order with the current installed apps:
    /// - Removed apps leave; everything else keeps its place.
    /// - An update that renames an app's launcher activity keeps the app's place.
    /// - New apps stay in the app list until added by the user.
    func reconcile(installed: [HomeAppInfo]) -> HomeOrder {
        let present = Set(installed.map(\.id))
        let known = Set(items.flatMap(\.apps))
        var added = installed.sortedByName().map(\.id).filter { !known.contains($0) }

        func current(_ app: HomeAppId) -> HomeAppId? {
            if present.contains(app) { return app }
            if let index = added.firstIndex(where: { $0.packageName == app.packageName && $0.profile == app.profile }) {
                return added.remove(at: index)
            }
            return nil
        }

        return mapItems { item in
            switch item {
            case .app(let id): return current(id).map(HomeItem.app)
            case .folder(var folder):
                folder.apps = folder.apps.compactMap(current)
                return .folder(folder)
            }
        }.normalized()
    }

    /// Default common Android apps for the dock on first run (matching Mirror Home's rule: dock only on
    /// first run, all apps in the app list).
    static let usualDockPackages = [
        "com.google.android.dialer",
        "com.android.dialer",
        "com.samsung.android.dialer",
        "com.google.android.apps.messaging",
        "com.samsung.android.messaging",
        "com.android.chrome",
        "com.google.android.GoogleCamera",
        "com.android.camera2",
        "com.sec.android.app.camera",
        "com.google.android.apps.photos",
        "com.google.android.gm",
        "com.android.settings",
    ]

    /// First-run order: up to 4 (or `limit`) usual apps in the dock, personal profile preferred.
    static func firstOrder(installed: [HomeAppInfo], usual: [String] = usualDockPackages, limit: Int = 4) -> HomeOrder {
        var chosen: [HomeItem] = []
        var seenPackages = Set<String>()
        for pkg in usual where chosen.count < min(limit, dockSize) {
            guard seenPackages.insert(pkg).inserted else { continue }
            if let app = installed.filter({ $0.id.packageName == pkg }).min(by: { $0.id.profile < $1.id.profile }) {
                chosen.append(.app(app.id))
            }
        }
        // Fallback when none of the usual packages exist (e.g. emulator or minimal phone).
        if chosen.isEmpty {
            for app in installed.sortedByName().prefix(min(limit, dockSize)) {
                chosen.append(.app(app.id))
            }
        }
        return HomeOrder(dock: chosen, grid: []).normalized()
    }
}

extension Array where Element == HomeAppInfo {
    func sortedByName() -> [HomeAppInfo] {
        sorted { a, b in
            let order = a.label.localizedStandardCompare(b.label)
            if order != .orderedSame { return order == .orderedAscending }
            if a.id.profile != b.id.profile { return a.id.profile < b.id.profile }
            return a.id.component < b.id.component
        }
    }
}
