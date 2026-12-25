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
        catalog.onChange = { [home] in home.changed($0) }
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
        home.clock.advance(2)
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

    @Test("A hand that carries an app out may take its time: the list and the folder stay until it lets go", arguments: [false, true])
    func slowDrag(fromFolder: Bool) throws {
        let app = TestHome.app(fromFolder ? "Clock" : "Radio")
        var start = CGPoint.zero
        if fromFolder {
            catalog.edit { $0.combine(draggedKey: app.key, ontoKey: TestHome.app("Notes").key, folderName: "Two") }
            let folder = try #require(catalog.order.items.first { if case .folder = $0 { true } else { false } })
            home.open(folder)
            home.clock.advance(2)
            start = home.folder.convert(try #require(home.folder.middle(of: app)), to: nil)
        } else {
            home.openList()
            home.clock.advance(2)
            let frame = try #require(home.list.grid.iconFrame(app))
            start = home.list.grid.convert(CGPoint(x: frame.midX, y: frame.midY), to: nil)
        }
        let free = CGPoint(x: home.spots.grid.midX, y: home.spots.grid.minY + 20)
        let view: NSView = fromFolder ? home.folder : home.list.grid
        view.mouseDown(with: event(.leftMouseDown, start, 1))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: start.x + 20, y: start.y), 1.1))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 20, y: 60), 1.2))
        #expect(home.drag?.item == .app(app))
        home.clock.advance(3)
        // AppKit sends neither the rest of the drag nor its end to a view that hid itself.
        #expect(!view.isHiddenOrHasHiddenAncestor && home.hitTest(start) === home)
        view.mouseDragged(with: event(.leftMouseDragged, free, 5))
        #expect(home.drag?.point == free)
        view.mouseUp(with: event(.leftMouseUp, free, 5.1))
        #expect(home.drag == nil && catalog.order.grid.contains(.app(app)))
        home.clock.advance(3)
        #expect(home.list.isHidden && home.folder.isHidden)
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

    /// macOS looks for the view under the pointer again for each event of two fingers.
    private func swipe(_ steps: [CGFloat], at point: CGPoint = CGPoint(x: 169, y: 400)) {
        for (index, up) in steps.enumerated() {
            home.hitTest(point)?.scrollWheel(with: TestHome.fingers(index == 0 ? .began : .changed, up: up))
        }
        home.hitTest(point)?.scrollWheel(with: TestHome.fingers(.ended))
        home.clock.advance(2)
    }

    @Test("Two fingers open and close the app list each time, and a list that cannot be seen takes no click")
    func swipesAgain() {
        let step = Self.size.height * HomeView.listReach / 8
        for _ in 0..<3 {
            swipe([4] + Array(repeating: step, count: 6))
            #expect(home.listShare.value == 1 && !home.list.isHidden)
            swipe([-4] + Array(repeating: -step, count: 6))
            #expect(home.listShare.value == 0 && home.list.isHidden)
        }
        // A little up, and the hand has not let go yet.
        home.scrollWheel(with: TestHome.fingers(.began, up: 4))
        home.scrollWheel(with: TestHome.fingers(.changed, up: 6))
        #expect(!home.list.isHidden && home.hitTest(CGPoint(x: 169, y: 400)) === home)
    }

    @Test("An icon stays where the hand puts it, with free places before it, also after a new start")
    func freePlace() throws {
        let start = try middle("Music"), place = 14
        let free = CGPoint(x: home.spots.grid.minX + home.spots.middle(place).x, y: home.spots.grid.minY + home.spots.middle(place).y)
        home.mouseDown(with: event(.leftMouseDown, start, 1))
        home.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: start.x + 20, y: start.y), 1.1))
        home.mouseDragged(with: event(.leftMouseDragged, free, 1.3))
        home.mouseUp(with: event(.leftMouseUp, free, 1.4))
        let shape = home.spots.layout.shape, music = TestHome.app("Music")
        #expect(catalog.order.place(of: music.key, in: shape) == place)
        // The others did not move.
        #expect(["Bank", "Notes", "Clock"].map { catalog.order.place(of: TestHome.app($0).key, in: shape) } == [0, 2, 3])
        #expect(try abs(middle("Music").x - free.x) < 1 && abs(middle("Music").y - free.y) < 10)
        #expect(HomeOrderFormat.read(HomeOrderFormat.write(catalog.order)) == catalog.order)
    }

    @Test("Over another icon a short rest makes a folder. A drop at once changes places")
    func overAnIcon() throws {
        func drag(rest: Double) throws {
            let start = try middle("Music"), end = try middle("Bank")
            home.mouseDown(with: event(.leftMouseDown, start, 1))
            home.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: start.x + 10, y: start.y), 1.1))
            // `beginDrag` reads the clock, so the test goes on from there.
            let now = ProcessInfo.processInfo.systemUptime + 5
            home.moveDrag(to: end, at: now)
            home.moveDrag(to: end, at: now + rest)
            home.mouseUp(with: event(.leftMouseUp, end, now + rest))
        }
        try drag(rest: 0.1)
        #expect(catalog.order.grid.prefix(2).map(\.key) == [TestHome.app("Music").key, TestHome.app("Bank").key])
        try drag(rest: 0.5)
        #expect(catalog.order.grid.first?.apps == [TestHome.app("Bank"), TestHome.app("Music")])
    }

    @Test("An app comes out of its folder in one movement, under the hand all the time")
    func outOfFolder() throws {
        let apps = ["Bank", "Music", "Notes"].map(TestHome.app)
        catalog.edit { $0.combine(draggedKey: apps[1].key, ontoKey: apps[0].key).combine(draggedKey: apps[2].key, ontoKey: "folder:1") }
        home.open(try #require(catalog.order.find("folder:1")))
        home.clock.advance(2)
        let folder = home.folder, panel = folder.panel.frame
        let start = CGPoint(x: panel.minX + panel.width / 6, y: panel.maxY - 40)
        folder.mouseDown(with: event(.leftMouseDown, start, 1))
        folder.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: start.x + 12, y: start.y), 1.1))
        #expect(folder.lifted == apps[0] && home.drag == nil)
        let free = CGPoint(x: home.spots.grid.maxX - 30, y: home.spots.grid.minY + 20)
        folder.mouseDragged(with: event(.leftMouseDragged, free, 1.2))
        #expect(folder.lifted == nil && !folder.isOpen && home.drag?.item == .app(apps[0]))
        home.clock.advance(2)
        folder.mouseUp(with: event(.leftMouseUp, free, 1.3))
        #expect(home.drag == nil && (home.hand.layer?.sublayers ?? []).isEmpty && home.cells[apps[0].key]?.isAway == false)
        #expect(catalog.order.folder(1)?.apps == [apps[1], apps[2]])
        let shape = home.spots.layout.shape
        #expect(catalog.order.place(of: apps[0].key, in: shape) == shape.size - 1)
    }

    @Test("Inside of its folder an app changes its place")
    func insideFolder() throws {
        let apps = ["Bank", "Music", "Notes"].map(TestHome.app)
        catalog.edit { $0.combine(draggedKey: apps[1].key, ontoKey: apps[0].key).combine(draggedKey: apps[2].key, ontoKey: "folder:1") }
        home.open(try #require(catalog.order.find("folder:1")))
        home.clock.advance(2)
        let panel = home.folder.panel.frame, start = CGPoint(x: panel.minX + panel.width / 6, y: panel.maxY - 40)
        let end = CGPoint(x: panel.maxX - panel.width / 6, y: start.y)
        home.folder.mouseDown(with: event(.leftMouseDown, start, 1))
        home.folder.mouseDragged(with: event(.leftMouseDragged, end, 1.1))
        home.folder.mouseUp(with: event(.leftMouseUp, end, 1.2))
        #expect(catalog.order.folder(1)?.apps == [apps[1], apps[2], apps[0]] && home.folder.isOpen && home.folder.lifted == nil)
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

    @Test("However hard the flick, the app list opens at a limited speed and never goes past its end")
    func hardFlick() {
        home.openList()
        home.limitList(80)
        #expect(home.listShare.velocity <= 3)
        var highest: CGFloat = 0
        for _ in 0..<120 {
            home.clock.advance(1 / 60)
            highest = max(highest, home.listShare.value)
        }
        #expect(highest <= 1.001 && home.listShare.value == 1)
    }

    @Test("Search has dark letters on a bright wallpaper only")
    func searchLetters() throws {
        func plain(_ grey: CGFloat) throws -> CGImage {
            let context = try #require(CGContext(data: nil, width: 90, height: 195, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(gray: grey, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 90, height: 195))
            return try #require(context.makeImage())
        }
        home.setWallpaper(try plain(0.95))
        #expect(home.capsule.isOnLight)
        home.setWallpaper(try plain(0.3))
        #expect(!home.capsule.isOnLight)
    }
}
