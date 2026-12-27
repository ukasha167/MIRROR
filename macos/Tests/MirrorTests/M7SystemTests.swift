import AppKit
import CoreSpotlight
import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// Unit tests for M7: Spotlight, Shortcuts and the battery widget.
@MainActor
@Suite("M7 system integration", .timeLimit(.minutes(1)))
struct M7SystemTests {
    private final class FakeSpotlight: SpotlightIndex, @unchecked Sendable {
        let lock = NSLock()
        var indexed: [SpotlightAppEntry] = []
        var deletedDomains: [String] = []

        func index(_ entries: [SpotlightAppEntry]) async {
            lock.withLock { indexed.append(contentsOf: entries) }
        }

        func deleteDomain(_ domain: String) async {
            lock.withLock { deletedDomains.append(domain) }
        }
    }

    @Test("The widget keeps the last charge and says that it is old")
    func widgetKeepsCharge() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mirror-widget-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WidgetSnapshotStore(folder: dir)
        store.save(WidgetSnapshot(phoneName: "Pixel", state: "Connected", battery: 76, isCharging: true), reloadWidget: false)
        store.save(WidgetSnapshot(phoneName: "Pixel", state: "Not nearby"), reloadWidget: false)
        #expect(store.load()?.battery == 76 && store.load()?.batteryIsOld == true && store.load()?.isCharging == false)
        store.save(WidgetSnapshot(phoneName: "Another"), reloadWidget: false)
        #expect(store.load()?.battery == nil)
    }

    @Test("Spotlight indexes phone apps with icons, parses activity back and clears on forget")
    func spotlightIndexing() async throws {
        let index = FakeSpotlight()
        let indexer = SpotlightIndexer(index: index)
        let id = HomeAppId(component: "com.whatsapp/.Main", profile: 0)
        let app = HomeAppInfo(id: id, label: "WhatsApp", iconHash: 1, startColor: 0, paused: false, isWork: false)
        let iconBytes = Data([0x89, 0x50, 0x4E, 0x47])

        indexer.update(apps: [app], phoneName: "Pixel 7 Pro") { _ in iconBytes }
        for _ in 0..<100 where index.lock.withLock({ index.indexed.isEmpty }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        let items = index.lock.withLock { index.indexed }
        #expect(items.count == 1)
        #expect(items[0].title == "WhatsApp")
        #expect(items[0].thumbnailData == iconBytes)
        #expect(items[0].makeSearchableItem().attributeSet.title == "WhatsApp")

        let activity = NSUserActivity(activityType: CSSearchableItemActionType)
        activity.userInfo = [CSSearchableItemActivityIdentifier: items[0].uniqueIdentifier]
        #expect(SpotlightIndexer.appId(from: activity) == id)
        // Hostile identifiers rejected
        #expect(SpotlightIndexer.appId(fromIdentifier: "dev.mirror.app.0.bad component") == nil)
        #expect(SpotlightIndexer.appId(fromIdentifier: "other.prefix") == nil)

        indexer.clear()
        for _ in 0..<100 where index.lock.withLock({ index.deletedDomains.count < 2 }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(index.lock.withLock { index.deletedDomains }.contains(SpotlightIndexer.domain))
    }

    @Test("Shortcuts intents query cached apps, return battery and toggle phone settings")
    func shortcutsIntents() async throws {
        let store = HomeStore.throwaway()
        defer { store.forget() }
        let id = HomeAppId(component: "com.spotify.music/.MainActivity", profile: 0)
        store.saveApps([HomeAppInfo(id: id, label: "Spotify", iconHash: 0, startColor: 0, paused: false, isWork: false)])

        let bridge = MirrorShortcutBridge.shared
        let prevStore = bridge.homeStore
        let prevBattery = bridge.batteryStatus
        let prevOpen = bridge.openApp
        let prevToggle = bridge.toggleSetting
        defer {
            bridge.homeStore = prevStore
            bridge.batteryStatus = prevBattery
            bridge.openApp = prevOpen
            bridge.toggleSetting = prevToggle
        }

        bridge.homeStore = { store }
        bridge.batteryStatus = { ("Pixel 7 Pro", 82, true) }
        var launched: HomeAppId?
        bridge.openApp = { launched = $0 }
        var toggled: QuickControl?
        bridge.toggleSetting = { toggled = $0; return true }

        let matched = try await PhoneAppQuery().entities(matching: "spot")
        #expect(matched.count == 1 && matched[0].name == "Spotify")

        _ = try await OpenPhoneAppIntent(app: matched[0]).perform()
        #expect(launched == id)

        let battery = try await GetPhoneBatteryIntent().perform()
        #expect(battery.value == 82)

        _ = try await TogglePhoneSettingIntent(setting: .doNotDisturb).perform()
        #expect(toggled == .doNotDisturb)
    }

    @Test("Battery widget snapshot saves, loads and clears cleanly")
    func widgetSnapshotRoundTrip() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mirror-widget-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WidgetSnapshotStore(folder: dir)

        let snap = WidgetSnapshot(
            phoneName: "Pixel 7 Pro", state: "Connected", battery: 76, isCharging: true,
            nowPlayingTitle: "Midnight City", nowPlayingArtist: "M83", isPlaying: true,
            liveUpdateTitle: "Uber", liveUpdateStatus: "4 min"
        )
        store.save(snap, reloadWidget: false)
        let loaded = store.load()
        #expect(loaded?.phoneName == "Pixel 7 Pro" && loaded?.battery == 76 && loaded?.isCharging == true)
        #expect(loaded?.nowPlayingTitle == "Midnight City" && loaded?.liveUpdateStatus == "4 min")

        store.clear(reloadWidget: false)
        #expect(store.load() == nil)
    }

    @Test("macOS may ask for the song's cover on any thread")
    func coverOffTheMainThread() async throws {
        let picture = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { $0.fill(); return true }
        let data = try #require(picture.tiffRepresentation)
        let artwork = try #require(SystemNowPlayingSink.artwork(data))
        nonisolated(unsafe) let cover = artwork
        let width = await withCheckedContinuation { done in
            DispatchQueue.global().async { done.resume(returning: cover.image(at: CGSize(width: 8, height: 8))?.size.width) }
        }
        #expect(width == 8)
    }
}
