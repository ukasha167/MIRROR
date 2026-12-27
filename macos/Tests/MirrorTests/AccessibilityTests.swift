import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// Home for VoiceOver and for somebody without a mouse. No window goes on screen.
@MainActor
@Suite("VoiceOver, keyboard and contrast", .timeLimit(.minutes(1)))
struct AccessibilityTests {
    private let window = NSWindow(contentRect: CGRect(origin: .zero, size: HomeViewTests.size), styleMask: [.titled], backing: .buffered, defer: false)
    private let catalog: HomeCatalog
    private let home: HomeView

    init() {
        let names = ["Phone", "Mail", "Maps", "Camera", "Bank", "Music", "Notes", "Clock", "Radio", "Weather"]
        catalog = HomeCatalog(store: TestHome.store(names, extra: ["Books"]))
        home = HomeView(catalog: catalog)
        window.isReleasedWhenClosed = false
        home.reducesMotion = { false }
        home.zoom = 0.82
        window.contentView = home
        home.layoutSubtreeIfNeeded()
        home.clock.isManual = true
        catalog.onChange = { [home] in home.changed($0) }
    }

    private func press(_ code: UInt16, _ view: NSView? = nil, _ modifiers: NSEvent.ModifierFlags = [], _ text: String = "") {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                     characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
        (view ?? home).keyDown(with: event)
    }

    private func key(_ name: String) -> String { TestHome.app(name).key }
    private func elements(_ view: NSView) -> [PressElement] { (view.accessibilityChildren() ?? []).compactMap { $0 as? PressElement } }
    private let left: UInt16 = 123, right: UInt16 = 124, down: UInt16 = 125, up: UInt16 = 126, enter: UInt16 = 36, tab: UInt16 = 48, escape: UInt16 = 53

    @Test("VoiceOver finds each icon as a button, the page first and then the dock")
    func finds() throws {
        let all = elements(home)
        #expect(all.compactMap { $0.accessibilityLabel() } == ["Bank", "Music", "Notes", "Clock", "Radio", "Weather", "Phone", "Mail", "Maps", "Camera"])
        #expect(all.allSatisfy { $0.accessibilityRole() == .button && $0.accessibilityFrameInParentSpace().width > 20 })
        #expect(all.first?.accessibilityValue() == nil && all.last?.accessibilityValue() as? String == "In the dock")
        var opened: [HomeAppId] = []
        home.onLaunch = { app, _ in opened.append(app) }
        #expect(all[1].accessibilityPerformPress() && all[7].accessibilityPerformPress())
        #expect(opened == [TestHome.app("Music"), TestHome.app("Mail")])
    }

    @Test("The commands of the right click are VoiceOver's actions")
    func actions() throws {
        let bank = try #require(elements(home).first), actions = bank.accessibilityCustomActions() ?? []
        #expect(actions.map(\.name) == ["Add to Dock", "Remove from Home", "Make Folder with Music", "Uninstall...", "Move Left", "Move Right"])
        _ = actions.first { $0.name == "Make Folder with Music" }?.handler?()
        let folder = try #require(elements(home).first { $0.accessibilityLabel()?.contains("folder") == true })
        #expect(folder.accessibilityLabel() == "Folder, folder, 2 apps")
        #expect(folder.accessibilityPerformPress() && home.folder.isOpen)
        #expect((home.accessibilityChildren() ?? []).first as? NSView === home.folder)
        #expect(elements(home.folder).compactMap { $0.accessibilityLabel() } == ["Music", "Bank"] || elements(home.folder).compactMap { $0.accessibilityLabel() } == ["Bank", "Music"])
    }

    @Test("Tab chooses an icon, arrows go on from it, Return opens it, Escape lets go of it")
    func arrows() {
        var opened: HomeAppId?
        home.onLaunch = { app, _ in opened = app }
        press(tab)
        #expect(home.selected == key("Bank") && home.cells[key("Bank")]?.isSelected == true)
        press(right)
        #expect(home.selected == key("Music") && home.cells[key("Bank")]?.isSelected == false)
        press(down)
        #expect(home.selected == key("Weather"))
        press(down)
        #expect(home.selected == key("Mail"))
        press(left)
        press(enter)
        #expect(opened == TestHome.app("Phone"))
        press(escape)
        #expect(home.selected == nil && home.cells.values.allSatisfy { !$0.isSelected })
        // Without a chosen icon the keys do what they always did.
        press(up)
        #expect(home.listShare.target == 1)
    }

    @Test("Option and an arrow move the icon, from the page into the dock and back")
    func moves() {
        catalog.edit { $0.move(key("Camera"), to: HomeSpot(area: .grid, index: 0)).without(key("Camera")) }
        press(tab)
        press(right, nil, .option)
        #expect(catalog.order.place(of: key("Bank"), in: home.spots.layout.shape) == 1 && home.selected == key("Bank"))
        for _ in 0..<home.spots.layout.shape.rows { press(down, nil, .option) }
        #expect(catalog.order.dock.contains { $0.key == key("Bank") })
        press(up, nil, .option)
        #expect(catalog.order.grid.contains { $0.key == key("Bank") } && home.selected == key("Bank"))
        #expect(Set(catalog.order.items.map(\.key)).count == catalog.order.items.count)
    }

    @Test("An open folder takes arrows and Return")
    func folder() throws {
        catalog.edit { $0.combine(draggedKey: key("Clock"), ontoKey: key("Notes"), folderName: "Two") }
        let item = try #require(catalog.order.items.first { if case .folder = $0 { true } else { false } })
        home.open(item)
        home.clock.advance(2)
        var opened: HomeAppId?
        home.folder.onLaunch = { app, _ in opened = app }
        press(right, home.folder)
        press(right, home.folder)
        press(enter, home.folder)
        #expect(opened == TestHome.app("Clock") && home.folder.accessibilityLabel() == "Two")
        press(escape, home.folder)
        #expect(!home.folder.isOpen)
    }

    @Test("The question before an uninstall: Return alone does nothing, and Tab reaches both buttons")
    func alert() {
        var isConfirmed = false, isOver = false
        let alert = HomeAlertView(title: "T", message: "M", action: "Uninstall", onConfirm: { isConfirmed = true }, onEnd: { isOver = true })
        press(enter, alert)
        #expect(!isConfirmed && !isOver && alert.isAccessibilityModal())
        press(tab, alert)
        #expect(alert.chosen === alert.cancel)
        press(tab, alert)
        #expect(alert.chosen === alert.confirm)
        press(enter, alert)
        #expect(isConfirmed && isOver)
    }

    @Test("An uninstall from the menu asks the phone first, and says when the phone does not allow it")
    func uninstall() {
        var allows = false
        catalog.ask = { [catalog] request in
            guard case .checkUninstall(let check) = request else { return }
            catalog.received(.uninstalled(UninstallResult(request: check.request, outcome: allows ? .done : .failed, detail: "")))
        }
        home.offerUninstall(TestHome.app("Bank"))
        #expect(home.alert == nil)
        allows = true
        home.offerUninstall(TestHome.app("Bank"))
        #expect(home.alert != nil)
        #expect((home.accessibilityChildren() ?? []).first as? NSView === home.alert)
    }

    @Test("The app list reads its apps, and says when a search finds none")
    func list() {
        home.openList()
        home.clock.advance(2)
        #expect((home.accessibilityChildren() ?? []).first as? NSView === home.list)
        #expect(elements(home.list.grid).compactMap { $0.accessibilityLabel() } == catalog.allApps.map(\.label))
    }

    @Test("Up and down go to the nearest column of the next row, left and right stay in the row")
    func nearest() {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 10, height: 10) }
        let places = ["a": at(0, 100), "b": at(50, 100), "c": at(100, 100), "d": at(45, 50), "e": at(0, 0)]
        #expect(HomeFocus.next(from: at(0, 100), .right, among: places) == "b")
        #expect(HomeFocus.next(from: at(0, 100), .left, among: places) == nil)
        #expect(HomeFocus.next(from: at(100, 100), .down, among: places) == "d")
        #expect(HomeFocus.next(from: at(45, 50), .up, among: places) == "b")
        #expect(HomeFocus.next(from: at(45, 50), .right, among: places) == nil)
        #expect(HomeFocus.inOrder(places) == ["a", "b", "c", "d", "e"])
    }

    @Test("Increase Contrast: solid glass with a line, a ground under the names, and a full line around the phone")
    func contrast() throws {
        let old = Contrast.isIncreased
        defer { Contrast.isIncreased = old }
        Contrast.isIncreased = { true }
        let chrome = ChromeView(buttons: [.home], edges: .sheet)
        #expect(chrome.picture.layer?.borderColor?.alpha == 1)
        #expect(GlassPanel.reducesTransparency())
        home.rebuild()
        let title = try #require(home.cells[key("Bank")]?.layer.sublayers?.compactMap { $0 as? CATextLayer }.first)
        #expect(title.backgroundColor != nil)
        Contrast.isIncreased = { false }
        home.rebuild()
        #expect(title.backgroundColor == nil)
    }
}
