import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// Home with hands on it. No window goes on screen.
@MainActor
@Suite("Home: the view", .timeLimit(.minutes(1)))
struct HomeViewTests {
    static let size = CGSize(width: 338, height: 732)
    private let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    private let catalog: HomeCatalog
    private let home: HomeView

    init() {
        let names = ["Phone", "Mail", "Maps", "Camera", "Bank", "Music", "Notes", "Clock"]
        catalog = HomeCatalog(store: TestHome.store(names, extra: ["Radio", "Weather"] + (1...40).map { "Tool \($0)" }))
        home = HomeView(catalog: catalog)
        window.isReleasedWhenClosed = false
        home.reducesMotion = { false }
        home.zoom = 0.82
        window.contentView = home
        home.layoutSubtreeIfNeeded()
        home.clock.isManual = true
    }

    private func event(_ type: NSEvent.EventType, _ point: CGPoint, _ time: Double) -> NSEvent { TestHome.mouse(type, point, at: time, in: window) }
    private func middle(_ name: String) throws -> CGPoint {
        let cell = try #require(home.cells[TestHome.app(name).key])
        let frame = home.frame(of: cell)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func openedList() throws -> CGPoint {
        home.openList()
        home.clock.advance(2)
        #expect(!home.list.isHidden && home.listShare.value == 1)
        let frame = try #require(home.list.grid.iconFrame(TestHome.app("Bank")))
        return home.list.grid.convert(CGPoint(x: frame.midX, y: frame.midY), to: nil)
    }

    @Test("A click opens the app from the place of its icon")
    func opens() throws {
        var opened: [(HomeAppId, CGRect)] = []
        home.onLaunch = { opened.append(($0, $1.rect)) }
        for name in ["Mail", "Notes"] {
            let point = try middle(name)
            home.mouseDown(with: event(.leftMouseDown, point, 1))
            home.mouseUp(with: event(.leftMouseUp, point, 1.05))
        }
        #expect(opened.map(\.0) == [TestHome.app("Mail"), TestHome.app("Notes")])
        #expect(opened.allSatisfy { $0.1.width == $0.1.height && $0.1.width == home.spots.icon })
        #expect(try opened.first?.1.contains(middle("Mail")) == true)
    }

    @Test("An app dragged out of the app list lands on Home, and its icon does not stay under the hand")
    func carriesOut() throws {
        let start = try openedList()
        let grid = home.list.grid
        grid.mouseDown(with: event(.leftMouseDown, start, 1))
        grid.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: start.x + 20, y: start.y), 1.1))
        #expect(home.drag != nil && home.listShare.target == 0 && home.hand.layer?.sublayers?.count == 1)
        // The list is gone long before the hand lets go. AppKit still sends the end to it.
        home.clock.advance(2)
        #expect(home.list.isHidden)
        let free = CGPoint(x: home.spots.grid.midX, y: home.spots.grid.minY + 20)
        grid.mouseDragged(with: event(.leftMouseDragged, free, 1.5))
        grid.mouseUp(with: event(.leftMouseUp, free, 1.6))
        #expect(home.drag == nil && (home.hand.layer?.sublayers ?? []).isEmpty)
        #expect(home.cells.values.allSatisfy { !$0.isAway })
        #expect(catalog.order.grid.filter { $0 == .app(TestHome.app("Bank")) }.count == 1)
        // And it can be opened there.
        var opened: HomeAppId?
        home.onLaunch = { app, _ in opened = app }
        let point = try middle("Bank")
        home.mouseDown(with: event(.leftMouseDown, point, 3))
        home.mouseUp(with: event(.leftMouseUp, point, 3.1))
        #expect(opened == TestHome.app("Bank"))
    }

    @Test("A drag whose end never comes does not leave an icon behind")
    func lostDrag() throws {
        let before = catalog.order
        func drag() throws {
            let point = try middle("Music")
            home.mouseDown(with: event(.leftMouseDown, point, 1))
            home.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: point.x + 60, y: point.y - 60), 1.2))
            #expect(home.drag != nil)
        }
        try drag()
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        #expect(home.drag == nil && (home.hand.layer?.sublayers ?? []).isEmpty && catalog.order == before)
        try drag()
        home.mouseDown(with: event(.leftMouseDown, CGPoint(x: 3, y: 400), 2))
        #expect(home.drag == nil && (home.hand.layer?.sublayers ?? []).isEmpty && catalog.order == before)
    }

    @Test("Up brings the app list under the fingers. Down from its top takes it away in the same way")
    func swipesList() throws {
        let reach = Self.size.height * HomeView.listReach
        home.scrollWheel(with: TestHome.fingers(.began, up: 10))
        for _ in 0..<5 { home.scrollWheel(with: TestHome.fingers(.changed, up: reach / 10)) }
        let share = home.listShare.value
        #expect(share > 0.4 && share < 0.7 && !home.list.isHidden)
        home.scrollWheel(with: TestHome.fingers(.ended))
        home.clock.advance(2)
        #expect(home.listShare.value == 1 && home.hasOverlay)
        let scroll = home.list.scroll
        #expect(scroll.isAtTop)
        scroll.scrollWheel(with: TestHome.fingers(.began, up: -10))
        for _ in 0..<6 { scroll.scrollWheel(with: TestHome.fingers(.changed, up: -reach / 10)) }
        #expect(home.listShare.value < 0.5 && home.listShare.value > 0.2)
        scroll.scrollWheel(with: TestHome.fingers(.ended))
        home.clock.advance(2)
        #expect(home.listShare.value == 0 && home.list.isHidden && !home.hasOverlay)
    }

    @Test("A short pull leaves the list open, and in the middle of the list down only scrolls")
    func keepsList() throws {
        _ = try openedList()
        let scroll = home.list.scroll
        scroll.scrollWheel(with: TestHome.fingers(.began, up: -4))
        scroll.scrollWheel(with: TestHome.fingers(.changed, up: -10))
        // The hand rests before it goes: no speed.
        Thread.sleep(forTimeInterval: 0.12)
        scroll.scrollWheel(with: TestHome.fingers(.ended))
        home.clock.advance(2)
        #expect(home.listShare.value == 1)
        scroll.contentView.scroll(to: .zero)
        #expect(!scroll.isAtTop)
        scroll.scrollWheel(with: TestHome.fingers(.began, up: -10))
        scroll.scrollWheel(with: TestHome.fingers(.changed, up: -200))
        scroll.scrollWheel(with: TestHome.fingers(.ended))
        #expect(home.listShare.value == 1)
    }

    @Test("Icons have the phone's shape")
    func shape() throws {
        catalog.ask = { [catalog] in
            guard case .list(let list) = $0 else { return }
            catalog.received(.entry(AppEntry(request: list.request, component: "com.example.mail/.Main", profile: 0, label: "Mail", iconHash: 1, paused: false, work: false)))
            catalog.received(.list(AppList(request: list.request, outcome: .done, count: 1, detail: "", iconCorner: 250)))
        }
        #expect(home.art.corner == 0.5)
        catalog.sync()
        #expect(catalog.iconCorner == 0.25 && home.art.corner == 0.25)
    }

    @Test("Home gets blurred while something covers it or the window changes its size, and sharp again")
    func blurs() {
        #expect(home.blurAmount == 0)
        home.veilUp()
        home.clock.advance(1)
        #expect(home.blurAmount == 1 && !home.blur.layer.isHidden)
        home.veilDown()
        home.clock.advance(0.1)
        #expect(home.blurAmount > 0.1 && home.blurAmount < 1)
        home.clock.advance(3)
        #expect(home.blurAmount == 0)
        home.setCover(1, after: 0.3)
        home.clock.advance(2)
        #expect(home.blurAmount == 1)
    }

    @Test("The bar at the bottom has the colour for the lower edge of the wallpaper, not for its middle")
    func barColour() throws {
        func wallpaper(top: CGFloat, bottom: CGFloat) throws -> CGImage {
            try #require(NSBitmapImageRep(data: SwitcherSamples.file(.png, width: 270, height: 600) { context in
                context.setFillColor(gray: top, alpha: 1)
                context.fill(CGRect(x: 0, y: 150, width: 270, height: 450))
                context.setFillColor(gray: bottom, alpha: 1)
                context.fill(CGRect(x: 0, y: 0, width: 270, height: 150))
            })?.cgImage)
        }
        home.setWallpaper(try wallpaper(top: 0.9, bottom: 0.1))
        #expect(home.isLight && !home.isLightBelow)
        home.setWallpaper(try wallpaper(top: 0.1, bottom: 0.9))
        #expect(!home.isLight && home.isLightBelow)
        home.openList()
        #expect(!home.isLightBelow)
    }

    /// Set `MIRROR_RENDER` to a folder to look at the pictures. Glass and blur exist only on screen.
    @Test("Draws its parts")
    func renders() throws {
        for (name, change) in [("home", {}), ("home-list", { home.openList(); home.clock.advance(2) })] as [(String, () -> Void)] {
            change()
            let bitmap = try #require(home.bitmapImageRepForCachingDisplay(in: home.bounds))
            home.cacheDisplay(in: home.bounds, to: bitmap)
            if let folder = ProcessInfo.processInfo.environment["MIRROR_RENDER"] {
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
            }
        }
    }
}
