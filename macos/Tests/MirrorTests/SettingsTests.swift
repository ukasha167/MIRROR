import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The settings window, what it changes, and the menu bar panel. No window goes on screen.
@MainActor
@Suite("Settings and menu bar panel", .timeLimit(.minutes(1)))
struct SettingsTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var looks: SavedLook { SavedLook(folder: folder) }

    private func dock() -> DockController {
        let desk = DeskController(adb: nil, server: nil, locator: { PhoneLocator(adb: $0) })
        return DockController(desk: desk, connector: PhoneConnector(looks: looks, clock: LinkTestClock()))
    }

    private func defaults() throws -> UserDefaults { try #require(UserDefaults(suiteName: "mirror-test-\(UUID().uuidString)")) }

    @Test("A name of the user's own stays after a restart, and an empty one brings the phone's back")
    func rename() throws {
        try looks.save(SavedPhone(name: "Pixel 7 Pro"))
        let dock = dock()
        dock.connector.rename("  Work phone \n")
        #expect(dock.model.facts.phone == "Work phone" && dock.model.facts.model == "Pixel 7 Pro")
        #expect(dock.connector.screen?.name == "Work phone")
        #expect(self.dock().connector.facts.phone == "Work phone")
        dock.connector.rename(String(repeating: "a", count: 100))
        #expect(dock.connector.facts.phone?.count == 40)
        dock.connector.rename(" ")
        #expect(dock.connector.facts.phone == "Pixel 7 Pro" && looks.load()?.ownName == nil)
    }

    @Test("Without a phone there is nothing to name")
    func renameNothing() {
        let dock = dock()
        dock.connector.rename("Work phone")
        #expect(dock.connector.facts.phone == nil && looks.load() == nil)
    }

    @Test("Motion and glass follow macOS, or are always full. An unknown value counts as the first")
    func motion() throws {
        #expect(MotionSettings.mac.reducesMotion(true) && !MotionSettings.mac.reducesMotion(false) && !MotionSettings.full.reducesMotion(true))
        #expect(MotionSettings.mac.reducesTransparency(true) && !MotionSettings.full.reducesTransparency(true))
        let defaults = try defaults()
        #expect(MotionSettings.load(from: defaults) == .mac)
        defaults.set("full", forKey: MotionSettings.key)
        #expect(MotionSettings.load(from: defaults) == .full)
        defaults.set("much", forKey: MotionSettings.key)
        #expect(MotionSettings.load(from: defaults) == .mac)
    }

    @Test("The choice about the clipboard is kept, and a reset forgets every choice")
    func clipboard() throws {
        let defaults = try defaults()
        let first = dock()
        first.keepClipboardChoice(in: defaults)
        first.desk.clipboardEnabled = false
        let second = dock()
        second.keepClipboardChoice(in: defaults)
        #expect(!second.desk.clipboardEnabled)
        defaults.set("full", forKey: MotionSettings.key)
        second.resetSettings(in: defaults)
        #expect(second.desk.clipboardEnabled && DockController.settingKeys.allSatisfy { defaults.object(forKey: $0) == nil })
    }

    @Test("The line under the phone's name says how it stands")
    func state() {
        func state(_ facts: ConnectFacts, isWatched: Bool = true) -> String { DockModel.state(facts, ConnectScreen(facts), isWatched: isWatched) }
        #expect(state(ConnectFacts()) == "No phone is paired")
        var facts = ConnectFacts(phone: "Pixel")
        facts.isSearching = true
        #expect(state(facts) == "Connecting" && state(facts, isWatched: false) == "Looking for the phone")
        facts.isReachable = true
        #expect(state(facts, isWatched: false) == "Connected")
        facts.session = .live
        #expect(state(facts) == "Connected")
        facts = ConnectFacts(phone: "Pixel")
        facts.cable = .notAllowed
        #expect(state(facts) == "Tap Allow on your phone" && state(facts, isWatched: false) == "Not nearby")
    }

    @Test("The panel tells what moves, and publishes only what changed")
    func panel() async throws {
        let dock = dock()
        var changes = 0
        let watcher = dock.model.$facts.dropFirst().sink { _ in changes += 1 }
        dock.model.update()
        #expect(changes == 0)
        dock.desk.transfers.update(.init(name: "a.jpg", toPhone: false, done: 1_000_000, total: 2_000_000))
        for _ in 0..<200 where dock.model.facts.transfer == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(dock.model.facts.transfer == "a.jpg from the phone: 1 MB of 2 MB" && !dock.model.facts.canStop && changes == 1)
        #expect(dock.model.facts.battery == nil)
        watcher.cancel()
        let panel = MenuPanel(dock)
        #expect(panel.view.fittingSize.width == MenuPanel.width && panel.grid.entries.map(\.name) == ["a.jpg"])
        // The line about the files needs its own space.
        let empty = MenuPanel(self.dock())
        #expect(panel.view.fittingSize.height > empty.view.fittingSize.height + 12)
    }

    @Test("Each tab of the settings has its own content")
    func tabs() throws {
        let tabs = try #require(SettingsWindow.make(dock().model).contentViewController as? NSTabViewController)
        #expect(tabs.tabViewItems.map(\.label) == ["General", "Phone", "Motion & Glass", "Trackpad", "Files & Clipboard", "Advanced"])
        #expect(tabs.tabViewItems.allSatisfy { $0.image != nil })
    }
}

