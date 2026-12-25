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
    /// Full squares. `HomeIconArt` cuts them.
    private(set) var icons: [HomeAppId: CGImage] = [:]
    /// The phone's icon shape: the radius of the corners as a part of the side. 0.5 is a circle.
    private(set) var iconCorner: CGFloat = 0.5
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
    /// What the phone has. An app gets its new hash when the new icon is here, so a break in between loses nothing.
    private var phoneHashes: [HomeAppId: UInt32] = [:]
    private var saving: Task<Void, Never>?
    private var launchCallbacks: [UInt32: (LaunchResult) -> Void] = [:]
    private var uninstallCallbacks: [UInt32: (UninstallResult) -> Void] = [:]

    init(store: HomeStore) {
        self.store = store
        loadCache()
    }

    var allApps: [HomeAppInfo] { Array(apps.values).sortedByName() }

    func loadCache() {
        let cachedApps = store.loadApps()
        if let corner = store.loadCorner() { iconCorner = corner }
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

    /// Whether the phone lets the user uninstall it. Without an answer nothing happens.
    func checkUninstall(_ id: HomeAppId, then done: @escaping (Bool) -> Void) {
        let number = nextRequest()
        uninstallCallbacks[number] = { done($0.outcome == .done) }
        ask(.checkUninstall(CheckUninstall(request: number, component: id.component, profile: id.profile)))
    }

    /// Only after the user confirmed it.
    func uninstall(_ id: HomeAppId, then done: @escaping (UninstallResult) -> Void) {
        let number = nextRequest()
        uninstallCallbacks[number] = done
        ask(.uninstall(UninstallApp(request: number, component: id.component, profile: id.profile)))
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
        saving?.cancel()
        saving = nil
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
        uninstallCallbacks = [:]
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
        uninstallCallbacks = [:]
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
        case .uninstalled(let result):
            if let callback = uninstallCallbacks.removeValue(forKey: result.request) { callback(result) }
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

        // The phone sends thousandths, and nothing above a circle makes sense.
        iconCorner = min(CGFloat(list.iconCorner) / 1000, 0.5)
        store.saveCorner(iconCorner)
        let oldApps = apps
        var updated: [HomeAppId: HomeAppInfo] = [:]
        var staleIcons: Set<HomeAppId> = []
        for entry in entries {
            let id = HomeAppId(component: entry.component, profile: entry.profile)
            let previous = oldApps[id]
            let sameIcon = previous?.iconHash == entry.iconHash && store.hasIcon(for: id)
            phoneHashes[id] = entry.iconHash
            let info = HomeAppInfo(
                id: id,
                label: entry.label.isEmpty ? id.packageName : entry.label,
                iconHash: sameIcon ? entry.iconHash : 0,
                startColor: previous?.startColor ?? 0,
                paused: entry.paused,
                isWork: entry.work
            )
            updated[id] = info
            if !sameIcon { staleIcons.insert(id) }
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
            if var info = self.apps[id], let hash = self.phoneHashes[id] {
                info.iconHash = hash
                if startColor != 0 { info.startColor = startColor }
                self.apps[id] = info
                self.saveSoon()
            }
            if image != nil { self.onChange(.icon(id)) }
            self.requestNextIcon()
        }
    }

    /// Icons come one after the other, and one file holds all apps.
    private func saveSoon() {
        guard saving == nil else { return }
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            saving = nil
            store.saveApps(Array(apps.values))
        }
    }

    private func nextRequest() -> UInt32 {
        lastRequest &+= 1
        return lastRequest
    }
}
