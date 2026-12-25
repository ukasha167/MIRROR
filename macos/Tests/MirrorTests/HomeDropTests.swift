import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// Remove and Uninstall under a carried icon. The phone's part is an array of questions.
@MainActor
@Suite("Home: remove and uninstall", .timeLimit(.minutes(1)))
struct HomeDropTests {
    private final class Phone {
        var checks: [CheckUninstall] = [], uninstalls: [UninstallApp] = []
    }
    private let window = NSWindow(contentRect: CGRect(origin: .zero, size: HomeViewTests.size), styleMask: [.titled], backing: .buffered, defer: false)
    private let catalog: HomeCatalog
    private let home: HomeView
    private let phone = Phone()

    init() {
        catalog = HomeCatalog(store: TestHome.store(["Phone", "Mail", "Maps", "Camera", "Bank", "Music", "Notes", "Clock"], extra: ["Radio"]))
        home = HomeView(catalog: catalog)
        window.isReleasedWhenClosed = false
        home.reducesMotion = { false }
        home.zoom = 0.82
        window.contentView = home
        home.layoutSubtreeIfNeeded()
        home.clock.isManual = true
        catalog.onChange = { [home] in home.changed($0) }
        catalog.ask = { [phone] in
            if case .checkUninstall(let check) = $0 { phone.checks.append(check) }
            if case .uninstall(let app) = $0 { phone.uninstalls.append(app) }
        }
    }

    private let music = TestHome.app("Music")

    private func answer(_ request: UInt32?, _ outcome: TaskOutcome) throws {
        catalog.received(.uninstalled(UninstallResult(request: try #require(request), outcome: outcome, detail: "")))
    }

    private func drop(on drop: HomeDrop) throws {
        home.moveDrag(to: try #require(home.dropBar.middle(of: drop)), at: 2)
        #expect(home.dropBar.aimed == drop)
        home.endDrag(drops: true)
        #expect(home.drag == nil && home.dropBar.drops.isEmpty && !home.coversStatus && (home.hand.layer?.sublayers ?? []).isEmpty)
    }

    @Test("The buttons come with the icon, Uninstall only when the phone allows it")
    func offers() throws {
        home.beginDrag(.app(music), at: CGPoint(x: 150, y: 300))
        #expect(home.dropBar.drops == [.remove] && home.coversStatus && phone.checks.map(\.component) == [music.component])
        try answer(phone.checks.first?.request, .failed)
        #expect(home.dropBar.drops == [.remove])
        home.endDrag(drops: false)
        #expect(home.dropBar.drops.isEmpty)
        // An answer that comes after the drag changes nothing.
        home.beginDrag(.app(music), at: CGPoint(x: 150, y: 300))
        home.endDrag(drops: false)
        try answer(phone.checks.last?.request, .done)
        #expect(home.dropBar.drops.isEmpty)
        // From the app list there is nothing to remove from Home.
        home.beginDrag(.app(TestHome.app("Radio")), at: CGPoint(x: 150, y: 300))
        #expect(home.dropBar.drops.isEmpty)
        try answer(phone.checks.last?.request, .done)
        #expect(home.dropBar.drops == [.uninstall])
    }

    @Test("Remove takes an app or a folder from Home, and the phone keeps the app")
    func removes() throws {
        home.beginDrag(.app(music), at: CGPoint(x: 150, y: 300))
        try drop(on: .remove)
        #expect(catalog.order.locationOf(music) == nil && catalog.apps[music] != nil && phone.uninstalls.isEmpty)
        catalog.edit { $0.combine(draggedKey: TestHome.app("Clock").key, ontoKey: TestHome.app("Notes").key, folderName: "Two") }
        let folder = try #require(catalog.order.items.first { if case .folder = $0 { true } else { false } })
        home.beginDrag(folder, at: CGPoint(x: 150, y: 300))
        #expect(home.dropBar.drops == [.remove])
        try drop(on: .remove)
        #expect(catalog.order.find(folder.key) == nil && catalog.order.locationOf(TestHome.app("Clock")) == nil)
    }

    @Test("Uninstall asks first. Cancel and Escape change nothing, on the phone or on Home")
    func asks() throws {
        let before = catalog.order.fixed(in: home.spots.layout.shape)
        for isKey in [false, true] {
            home.beginDrag(.app(music), at: CGPoint(x: 150, y: 300))
            try answer(phone.checks.last?.request, .done)
            try drop(on: .uninstall)
            let alert = try #require(home.alert)
            // Clicks beside the card reach nothing.
            #expect(phone.uninstalls.isEmpty && home.hitTest(CGPoint(x: 5, y: 5)) === alert)
            if isKey {
                let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1, windowNumber: 0, context: nil,
                                              characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)
                alert.keyDown(with: try #require(escape))
            } else {
                alert.cancel.onPress()
            }
            alert.confirm.onPress()
            #expect(home.alert == nil && phone.uninstalls.isEmpty && catalog.order.fixed(in: home.spots.layout.shape) == before)
        }
    }

    @Test("After the yes the phone uninstalls it once, and Home lets go of it only when the phone did", arguments: [TaskOutcome.done, .failed])
    func uninstalls(outcome: TaskOutcome) throws {
        home.beginDrag(.app(music), at: CGPoint(x: 150, y: 300))
        try answer(phone.checks.last?.request, .done)
        try drop(on: .uninstall)
        let alert = try #require(home.alert)
        alert.confirm.onPress()
        alert.confirm.onPress()
        #expect(phone.uninstalls.map(\.component) == [music.component] && catalog.order.locationOf(music) != nil)
        try answer(phone.uninstalls.first?.request, outcome)
        #expect((catalog.order.locationOf(music) == nil) == (outcome == .done))
    }
}
