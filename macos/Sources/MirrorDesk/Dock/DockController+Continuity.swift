import AppKit
import Combine
import Foundation
import MirrorLink

/// Wires M7 Continuity UI (call banner, menu bar Live Updates), Spotlight indexing,
/// Shortcuts AppIntents bridge, and Battery Widget snapshots into `DockController`.
extension DockController {
    func startContinuity() {
        let continuity = desk.continuity
        continuity.onOpenNotification = { [weak self] key, app in
            self?.openFromNotification(key: key, package: app)
        }
        continuity.onOpenOnPhone = { [weak self] key in
            self?.desk.continuity.open(key: key, display: 0)
        }

        let calls = CallBannerPanel()
        calls.onAction = { [weak continuity] key, action in
            continuity?.sendCall(key: key, action: action)
        }
        calls.onAnswer = { [weak continuity] in continuity?.answer($0) }
        callBanner = calls

        liveUpdateBar = LiveUpdateBar(continuity: continuity) { [weak self] update in
            self?.openFromNotification(key: update.key, package: update.app)
        }

        songItem = SongItem(continuity: continuity)

        let taken = continuity.calls
        continuity.$incomingCall.combineLatest(taken.$active.map { $0?.call }.removeDuplicates())
            // They publish before they change, and the panel reads the call's state.
            .receive(on: DispatchQueue.main).sink { [weak self] call, active in MainActor.assumeIsolated {
            if let active {
                self?.callBanner?.show(active, in: taken)
            } else if let call {
                self?.callBanner?.show(call)
            } else {
                self?.callBanner?.hide()
            }
        } }.store(in: &continuityWatchers)

        // They publish before they change, so read them one turn later.
        continuity.$liveUpdates.map { _ in }.merge(with: model.$facts.map { _ in })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.writeWidgetSnapshot() } }.store(in: &continuityWatchers)

        model.$facts.map(\.nowPlaying).removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.updateQuickMusic() }
        }.store(in: &continuityWatchers)

        wireShortcuts()
        indexCachedAppsForSpotlight()
        writeWidgetSnapshot()
    }

    func updateQuickMusic() {
        window?.quickSettings?.nowPlaying = model.facts.nowPlaying
        window?.quickSettings?.onMedia = { [weak self] in self?.desk.continuity.sendMedia($0) }
    }

    func noteInput() {
        idle.noteActivity()
        desk.continuity.lastInput = Date()
    }

    func stopContinuity() {
        callBanner?.hide()
        liveUpdateBar?.stop()
        songItem?.stop()
        continuityWatchers.removeAll()
    }

    func forgetContinuity() {
        desk.continuity.forget()
        spotlight.clear()
        widgetStore.clear()
    }

    func indexAppsForSpotlight(_ catalog: HomeCatalog) {
        let name = connector.facts.phone ?? "Mirror"
        let store = MirrorWindowController.homeStore()
        spotlight.update(apps: catalog.allApps, phoneName: name) { store.loadIconData(for: $0) }
    }

    func indexCachedAppsForSpotlight() {
        guard let name = connector.facts.phone else { return }
        let store = MirrorWindowController.homeStore()
        let apps = store.loadApps()
        guard !apps.isEmpty else { return }
        spotlight.update(apps: apps, phoneName: name) { store.loadIconData(for: $0) }
    }

    public func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                            restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        handleSpotlightActivity(userActivity)
    }

    func handleSpotlightActivity(_ userActivity: NSUserActivity) -> Bool {
        guard let appId = SpotlightIndexer.appId(from: userActivity) else { return false }
        openPhoneApp(appId)
        return true
    }

    func openPhoneApp(_ appId: HomeAppId) {
        showWindow()
        guard let window else { return }
        if let catalog = window.homeCatalog, window.isMacHomeActive, window.status == .live || window.status == .weak {
            catalog.launch(appId)
        } else {
            lastApp = appId.packageName
            window.lastApp = appId.packageName
        }
    }

    private func openFromNotification(key: String, package: String) {
        showWindow()
        if let display = window?.displayID, display > 0 {
            desk.continuity.open(key: key, display: UInt32(display))
        } else if !package.isEmpty {
            // The session starts with the app, and the notification's own place follows with the first picture.
            lastApp = package
            window?.lastApp = package
            waitingNotice = (key, Date())
        }
    }

    /// The user may take a while to unlock, and after two minutes the click is old.
    func openWaitingNotice() {
        guard let waiting = waitingNotice, let display = window?.displayID, display > 0 else { return }
        waitingNotice = nil
        guard Date().timeIntervalSince(waiting.since) < 120 else { return }
        desk.continuity.open(key: waiting.key, display: UInt32(display))
    }

    func writeWidgetSnapshot() {
        let facts = model.facts
        let playing = facts.nowPlaying
        let live = desk.continuity.preferences.liveUpdatesEnabled ? desk.continuity.liveUpdates.first { !$0.isCall } : nil
        let snapshot = WidgetSnapshot(
            phoneName: facts.phone,
            state: facts.state,
            battery: facts.battery,
            isCharging: facts.isCharging,
            nowPlayingTitle: playing?.title,
            nowPlayingArtist: playing?.subtitle,
            isPlaying: playing?.isPlaying ?? false,
            liveUpdateTitle: live?.title,
            liveUpdateStatus: live?.pillText()
        )
        widgetStore.save(snapshot)
    }

    private func wireShortcuts() {
        let bridge = MirrorShortcutBridge.shared
        bridge.showPhone = { [weak self] in self?.showWindow() }
        bridge.openApp = { [weak self] appId in self?.openPhoneApp(appId) }
        bridge.sendFiles = { [weak self] urls in
            guard let self, let drop = self.window?.onDropFiles else { return false }
            drop(urls)
            return true
        }
        bridge.toggleSetting = { [weak self] control in
            guard let self, let quick = self.window?.quickSettings, self.hasPicture else { return false }
            if !quick.hasData { quick.onRefresh() }
            quick.toggle(control)
            return true
        }
        bridge.batteryStatus = { [weak self] in
            guard let self else { return (nil, nil, false) }
            let facts = self.model.facts
            return (facts.phone, facts.battery, facts.isCharging)
        }
        bridge.homeStore = { MirrorWindowController.homeStore() }
    }
}
