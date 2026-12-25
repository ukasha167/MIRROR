import CoreGraphics
import Foundation
import MirrorLink

/// Keeps Mac Home's app list, icons, and user order in sync with the phone over link 1.5.
/// Loads cached state from `HomeStore` immediately so Home renders before the phone answers.
@MainActor
final class HomeCatalog {
    enum Change {
        case apps
        case order
        case icon(HomeAppId)
    }

    private let store: HomeStore
    private(set) var apps: [HomeAppId: HomeAppInfo] = [:]
    private(set) var order = HomeOrder()
    private(set) var icons: [HomeAppId: CGImage] = [:]
    private(set) var isSupported = true
    private(set) var hasSynced = false

    var ask: (AppRequest) -> Void = { _ in }
    var onChange: (Change) -> Void = { _ in }
    var onUnsupported: () -> Void = {}

    private var lastRequest: UInt32 = 0
    private var listRequest: UInt32?
    private var listed: [AppEntry] = []
    private var iconQueue: [HomeAppId] = []
    private var iconInFlight: (request: UInt32, id: HomeAppId)?
    private var launchCallbacks: [UInt32: (LaunchResult) -> Void] = [:]

    init(store: HomeStore = .standard) {
        self.store = store
        loadCache()
    }

    var allApps: [HomeAppInfo] { Array(apps.values).sortedByName() }

    func loadCache() {
        let cachedApps = store.loadApps()
        apps = Dictionary(cachedApps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if let saved = store.loadOrder() {
            order = cachedApps.isEmpty ? saved : saved.reconcile(installed: cachedApps)
        } else if !cachedApps.isEmpty {
            order = HomeOrder.firstOrder(installed: cachedApps)
        } else {
            order = HomeOrder()
        }
        icons = [:]
        // Preload visible Home icons immediately so first paint has no placeholders.
        for id in order.items.flatMap(\.apps) {
            if let image = store.loadIcon(for: id) { icons[id] = image }
        }
    }

    func icon(for id: HomeAppId) -> CGImage? {
        if let cached = icons[id] { return cached }
        if let disk = store.loadIcon(for: id) {
            icons[id] = disk
            return disk
        }
        return nil
    }

    func info(for id: HomeAppId) -> HomeAppInfo? { apps[id] }

    func info(forPackage package: String) -> HomeAppInfo? {
        if let location = order.locationOf(package: package) {
            let item = order.list(location.area)[location.itemIndex]
            if let id = item.apps.first(where: { $0.packageName == package }), let info = apps[id] { return info }
        }
        return apps.values.filter { $0.id.packageName == package }.min { $0.id.profile < $1.id.profile }
    }

    func edit(_ change: (HomeOrder) -> HomeOrder) {
        let next = change(order)
        guard next != order else { return }
        order = next
        store.saveOrder(next)
        onChange(.order)
    }

    /// Asks the phone for the current app catalog.
    func sync() {
        guard isSupported else { return }
        let number = nextRequest()
        listRequest = number
        listed = []
        ask(.list(ListApps(request: number)))
    }

    /// Launches `(id.component, id.profile)` on the phone's virtual display.
    func launch(_ id: HomeAppId, then done: @escaping (LaunchResult) -> Void = { _ in }) {
        let number = nextRequest()
        launchCallbacks[number] = done
        ask(.launch(LaunchApp(request: number, component: id.component, profile: id.profile)))
    }

    func unsupported() {
        guard isSupported else { return }
        isSupported = false
        listRequest = nil
        iconQueue = []
        iconInFlight = nil
        onUnsupported()
    }

    /// Wipes in-memory and disk state when the user forgets the phone.
    func forget() {
        store.forget()
        apps = [:]
        order = HomeOrder()
        icons = [:]
        hasSynced = false
        isSupported = true
        listRequest = nil
        listed = []
        iconQueue = []
        iconInFlight = nil
        launchCallbacks = [:]
        onChange(.apps)
    }

    /// Resets transient network state on a new session while preserving cached apps and order.
    func sessionReset() {
        isSupported = true
        listRequest = nil
        listed = []
        iconQueue = []
        iconInFlight = nil
        launchCallbacks = [:]
    }

    // MARK: - Incoming link 1.5 answers

    func received(_ answer: LinkSession.AppAnswer) {
        switch answer {
        case .entry(let entry):
            if entry.request == listRequest { listed.append(entry) }
        case .list(let list):
            guard list.request == listRequest else { return }
            listRequest = nil
            finishList(list)
        case .changed:
            sync()
        case .icon(let message):
            receivedIcon(message)
        case .launched(let result):
            if let callback = launchCallbacks.removeValue(forKey: result.request) { callback(result) }
        }
    }

    private func finishList(_ list: AppList) {
        let entries = listed
        listed = []
        switch list.outcome {
        case .done where entries.count == Int(list.count): break
        case .notSupported:
            unsupported()
            return
        case .done, .failed, .notOnDisplay:
            return
        }

        let oldApps = apps
        var updated: [HomeAppId: HomeAppInfo] = [:]
        var staleIcons: Set<HomeAppId> = []
        for entry in entries {
            let id = HomeAppId(component: entry.component, profile: entry.profile)
            let previous = oldApps[id]
            let sameIcon = previous?.iconHash == entry.iconHash
            let startColor = sameIcon ? (previous?.startColor ?? 0) : 0
            let info = HomeAppInfo(
                id: id,
                label: entry.label.isEmpty ? id.packageName : entry.label,
                iconHash: entry.iconHash,
                startColor: startColor,
                paused: entry.paused,
                isWork: entry.work
            )
            updated[id] = info
            if !sameIcon || !store.hasIcon(for: id) {
                staleIcons.insert(id)
                if !sameIcon { icons[id] = nil }
            }
        }
        apps = updated
        let installedList = Array(updated.values)
        store.saveApps(installedList)
        store.pruneIcons(keeping: Set(updated.keys))

        let savedOrder = store.loadOrder()
        let nextOrder: HomeOrder
        if let savedOrder {
            nextOrder = savedOrder.reconcile(installed: installedList)
        } else if !order.items.isEmpty {
            nextOrder = order.reconcile(installed: installedList)
        } else {
            nextOrder = HomeOrder.firstOrder(installed: installedList)
        }
        if nextOrder != order || savedOrder == nil {
            order = nextOrder
            store.saveOrder(nextOrder)
        }
        hasSynced = true
        onChange(.apps)
        queueIcons(staleIcons)
    }

    /// Prioritizes visible Home icons (dock, then grid) before the rest of the app drawer.
    private func queueIcons(_ needed: Set<HomeAppId>) {
        guard !needed.isEmpty else { return }
        var ordered: [HomeAppId] = []
        var seen = Set<HomeAppId>()
        for id in order.items.flatMap(\.apps) where needed.contains(id) && seen.insert(id).inserted {
            ordered.append(id)
        }
        for app in allApps where needed.contains(app.id) && seen.insert(app.id).inserted {
            ordered.append(app.id)
        }
        iconQueue = ordered
        requestNextIcon()
    }

    private func requestNextIcon() {
        guard iconInFlight == nil, !iconQueue.isEmpty else { return }
        let id = iconQueue.removeFirst()
        let number = nextRequest()
        iconInFlight = (number, id)
        ask(.icon(GetAppIcon(request: number, component: id.component, profile: id.profile)))
    }

    private func receivedIcon(_ message: MirrorLink.AppIcon) {
        let id = HomeAppId(component: message.component, profile: message.profile)
        if iconInFlight?.request == message.request { iconInFlight = nil }
        let store = self.store
        let png = message.png
        let startColor = message.startColor
        Task { [weak self] in
            let image = await Task.detached(priority: .utility) { () -> CGImage? in
                guard let decoded = PhonePicture.icon(png) else { return nil }
                store.saveIcon(png, for: id)
                return decoded
            }.value
            guard let self else { return }
            if let image { self.icons[id] = image }
            if startColor != 0, var info = self.apps[id], info.startColor != startColor {
                info.startColor = startColor
                self.apps[id] = info
                self.store.saveApps(Array(self.apps.values))
            }
            if image != nil { self.onChange(.icon(id)) }
            self.requestNextIcon()
        }
    }

    private func nextRequest() -> UInt32 {
        lastRequest &+= 1
        return lastRequest
    }
}
