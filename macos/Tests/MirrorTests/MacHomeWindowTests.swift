import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The Mac's own Home, apps and the App Switcher in the Dock app's window. No window goes on screen, so everything
/// that moves is at its end at once unless a test holds the clock.
@MainActor
@Suite("Home in the window", .timeLimit(.minutes(1)))
struct MacHomeWindowTests {
    private typealias Parts = ScreenPartsTests
    private let session = MirrorWindowStatusTests.FakeSession(followsPhone: true, hasHome: true, hasTasks: true, hasApps: true)
    private let window: MirrorWindowController
    private let home: HomeView, stage: AppStageView, switcher: SwitcherView
    private let mail = TestHome.app("Mail")

    init() throws {
        let store = TestHome.store(["Mail", "Maps", "Bank", "Clock", "Notes"])
        MirrorWindowController.homeStore = { store }
        window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "", serverPath: "", mode: .defaultDesk,
            phoneShape: true, phoneSize: CGSize(width: 411, height: 891), isMain: true, session: session)
        MirrorWindowController.homeStore = { .throwaway() }
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        window.sizeDeskWindow()
        window.surface.reducesMotion = { false }
        (home, stage, switcher) = (try #require(window.macHome), try #require(window.stage), try #require(window.switcher))
        home.reducesMotion = { false }
        stage.reducesMotion = { false }
        switcher.reducesMotion = { false }
        // As the Dock app does it: a screen covers the picture until the phone is there.
        window.show(ConnectScreen(ConnectFacts()))
        window.startSession()
        window.hasPicture = true
        window.received(.live)
        window.received(.display(7))
        window.received(.screen(Parts.bars))
        window.show(nil)
        window.chrome.layoutSubtreeIfNeeded()
    }

    private func front(_ name: String, task: UInt32) {
        window.received(.screen(.front(FrontApp(task: task, app: "com.example.\(name.lowercased())", label: name, hidesTopBar: false, hidesBottomBar: false))))
    }

    private var launches: [LaunchApp] { session.askedApps.compactMap { if case .launch(let launch) = $0 { launch } else { nil } } }

    private func launchMail() throws {
        home.open(try #require(home.catalog.order.find(mail.key)))
    }

    private func openMail() throws {
        try launchMail()
        window.watch?.came(try MirrorFrameSinkTests.picture())
        front("Mail", task: 11)
        window.surface.frames.submit(pixelBuffer: try MirrorFrameSinkTests.picture())
    }

    private func answer(_ names: [String], visible: Bool = true) throws {
        guard case .list(let list)? = session.asked.last(where: { if case .list = $0 { true } else { false } }) else { return #expect(Bool(false)) }
        for (index, name) in names.enumerated() {
            window.received(.task(SwitcherSamples.info(UInt32(11 + index), name, visible: visible && index == 0, request: list.request)))
        }
        window.received(.task(.list(TaskList(request: list.request, outcome: .done, count: UInt8(names.count), detail: ""))))
    }

    @Test("A session begins on the Mac's Home, sharp, with the keyboard, and the phone's own Home stays hidden")
    func begins() {
        #expect(window.isMacHomeActive && window.homeScene == .home && !home.isHidden && window.surface.isHidden)
        #expect(window.window.firstResponder === home && home.blurAmount == 0)
        #expect(session.askedApps.contains { if case .list = $0 { true } else { false } })
    }

    @Test("An app shows its own look until the phone's picture of it is there, and never another picture")
    func opens() async throws {
        window.surface.frames.submit(pixelBuffer: try MirrorFrameSinkTests.picture(moved: true))
        try launchMail()
        #expect(launches.map(\.component) == [mail.component] && window.homeScene == .opening && window.surface.isHidden)
        let card = try #require(stage.card)
        #expect(card.look.name == "Mail" && card.look.icon != nil && card.look.start != nil && !card.isLive)
        // Still the picture from before, also when the app is in front already.
        window.watch?.came(try MirrorFrameSinkTests.picture(moved: true))
        front("Mail", task: 11)
        #expect(!card.isLive && window.homeScene == .opening)
        window.watch?.came(try MirrorFrameSinkTests.picture())
        #expect(await mainEventually { window.homeScene == .app })
        #expect(stage.state == .empty && !window.surface.isHidden && home.isHidden && window.window.firstResponder === window.surface)
        #expect(home.cells.values.allSatisfy { !$0.isAway })
    }

    @Test("An app that looks like Home shows after a short time all the same, and one that never comes gives Home back")
    func limits() async throws {
        try launchMail()
        front("Mail", task: 11)
        #expect(await mainEventually { window.homeScene == .app })
        window.homeBar(.ended(.home))
        try launchMail()
        guard let launch = launches.last else { return #expect(Bool(false)) }
        window.received(.app(.launched(LaunchResult(request: launch.request, outcome: .failed, detail: "gone"))))
        #expect(window.homeScene == .home && window.pending == nil && !home.isHidden && home.blurAmount == 0)
    }

    @Test("An app opened again right after Home waits for its own picture, not for the late one of the phone's Home")
    func atOnce() async throws {
        let (homePicture, app) = (try MirrorFrameSinkTests.picture(moved: true), try MirrorFrameSinkTests.picture())
        let memory = try #require(window.watch?.home)
        memory.front(isHome: true, at: 0)
        memory.looked(homePicture, try #require(PictureSample(homePicture)), at: 0)
        memory.front(isHome: false, at: 1)
        try openMail()
        #expect(await mainEventually { window.homeScene == .app })
        window.homeBar(.ended(.home))
        window.received(.screen(.front(Parts.home)))
        // The last picture here is still the app's.
        try launchMail()
        window.watch?.came(homePicture)
        front("Mail", task: 11)
        try await Task.sleep(for: .milliseconds(100))
        #expect(window.homeScene == .opening && window.surface.isHidden)
        window.watch?.came(app)
        #expect(await mainEventually { window.homeScene == .app })
    }

    @Test("On a slow connection the phone's old Home never shows in place of the app")
    func slow() async throws {
        let old = try MirrorFrameSinkTests.picture(moved: true)
        window.surface.frames.submit(pixelBuffer: old)
        try launchMail()
        front("Mail", task: 11)
        window.watch?.came(old)
        // Longer than the first limit.
        try await Task.sleep(for: .milliseconds(700))
        #expect(window.homeScene == .opening && window.surface.isHidden)
        window.watch?.came(try MirrorFrameSinkTests.picture())
        #expect(await mainEventually { window.homeScene == .app })
    }

    @Test("The bar takes the app along. Let go fast it lands in its icon, let go low it goes back")
    func bar() async throws {
        try openMail()
        #expect(await mainEventually { window.homeScene == .app })
        let homes = session.homes.count
        window.homeBar(.moved(CGVector(dx: 0, dy: 60)))
        #expect(stage.state == .held && !home.isHidden && home.blurAmount == 1 && window.surface.isHidden)
        #expect(stage.card?.place.rect == HomeDrag.place(CGVector(dx: 0, dy: 60), in: window.surface.bounds.size))
        window.homeBar(.ended(.nothing))
        #expect(await mainEventually { window.homeScene == .app })
        #expect(!window.surface.isHidden && session.homes.count == homes)
        window.homeBar(.moved(CGVector(dx: 0, dy: 60)))
        stage.clock.isManual = true
        window.homeBar(.ended(.home, speed: CGVector(dx: 0, dy: 900)))
        #expect(stage.state == .closing && window.homeScene == .home && session.homes.count == homes + 1 && window.lastApp == nil)
        #expect(home.cells[mail.key]?.isAway == true)
        stage.clock.advance(3)
        #expect(stage.state == .empty && home.cells[mail.key]?.isAway == false && home.blurAmount == 0)
    }

    @Test("The same card goes from the window under the hand into the App Switcher and back")
    func oneCard() async throws {
        try openMail()
        #expect(await mainEventually { window.homeScene == .app })
        switcher.clock.isManual = true
        stage.clock.isManual = true
        window.homeBar(.moved(CGVector(dx: 0, dy: 150)))
        let card = try #require(stage.card), place = card.place
        window.homeBar(.rested)
        try answer(["Mail", "Maps"])
        #expect(switcher.isShown && switcher.cards.first?.card === card && card.place == place && stage.state == .empty)
        window.homeBar(.moved(CGVector(dx: 10, dy: 170)))
        #expect(card.place.rect == HomeDrag.place(CGVector(dx: 10, dy: 170), in: window.surface.bounds.size))
        window.homeBar(.ended(.recents))
        switcher.clock.advance(2)
        #expect(abs(card.place.rect.midX - switcher.layout.rect(0).midX) < 1 && switcher.cards.count == 2)
        switcher.click(at: CGPoint(x: card.place.rect.midX, y: card.place.rect.midY))
        #expect(stage.card === card && stage.state == .opening)
        stage.clock.advance(2)
        #expect(window.homeScene == .app && !window.surface.isHidden)
    }

    @Test("On Home a hand that rests over the bar opens the App Switcher, and Home behind it stays blurred")
    func deckFromHome() throws {
        window.homeBar(.moved(CGVector(dx: 0, dy: 80)))
        #expect(home.blurAmount > 0.4 && stage.state == .empty)
        window.homeBar(.rested)
        try answer(["Mail", "Maps"], visible: false)
        #expect(switcher.isShown && switcher.cards.count == 2 && home.blurAmount == 1 && window.window.firstResponder === switcher)
        window.homeBar(.ended(.recents))
        #expect(switcher.isShown)
        window.homeBar(.ended(.home))
        #expect(!switcher.isShown && window.homeScene == .home && home.blurAmount == 0 && window.window.firstResponder === home)
        // Let go before it rested, but slowly: the same.
        window.homeBar(.moved(CGVector(dx: 0, dy: 80)))
        window.homeBar(.ended(.recents))
        try answer(["Mail"], visible: false)
        #expect(switcher.isShown)
    }

    @Test("Another app from the App Switcher waits for its picture as one from Home does")
    func chooses() async throws {
        try openMail()
        #expect(await mainEventually { window.homeScene == .app })
        window.toggleSwitcher()
        try answer(["Mail", "Maps"])
        switcher.model.choose(1)
        #expect(window.homeScene == .opening && window.lastApp == "com.example.maps" && stage.card?.look.package == "com.example.maps")
        // It is on the stage, and not only its owner knows it.
        #expect(stage.card?.layer.superlayer === stage.layer)
        window.watch?.came(try MirrorFrameSinkTests.picture(moved: true))
        front("Maps", task: 12)
        #expect(await mainEventually { window.homeScene == .app })
    }

    @Test("A click beside the cards goes Home, and the app lands in its icon")
    func besideCards() async throws {
        try openMail()
        #expect(await mainEventually { window.homeScene == .app })
        window.toggleSwitcher()
        try answer(["Mail", "Maps"])
        let homes = session.homes.count
        stage.clock.isManual = true
        switcher.click(at: CGPoint(x: 5, y: 5))
        #expect(!switcher.isShown && window.homeScene == .home && stage.state == .closing && session.homes.count == homes + 1 && window.lastApp == nil)
        #expect(stage.card?.layer.superlayer === stage.layer)
        stage.clock.advance(3)
        #expect(stage.state == .empty && !home.isHidden && home.blurAmount == 0)
    }

    @Test("A long press on the bar opens the App Switcher, and letting go changes nothing. A short one goes Home")
    func longPress() async throws {
        try openMail()
        #expect(await mainEventually { window.homeScene == .app })
        let bar = try #require(window.overlay?.homeBar)
        func press(_ type: NSEvent.EventType, _ time: Double, x: CGFloat = 150) -> NSEvent { TestHome.mouse(type, CGPoint(x: x, y: 8), at: time, in: window.window) }
        bar.mouseDown(with: press(.leftMouseDown, 1))
        #expect(await mainEventually { session.asked.contains { if case .list = $0 { true } else { false } } })
        try answer(["Mail", "Maps"])
        bar.mouseDragged(with: press(.leftMouseDragged, 1.6, x: 170))
        bar.mouseUp(with: press(.leftMouseUp, 1.7))
        #expect(switcher.isShown && switcher.cards.count == 2)
        switcher.click(at: CGPoint(x: 5, y: 5))
        window.received(.screen(.front(Parts.home)))
        try openMail()
        #expect(await mainEventually { window.homeScene == .app })
        bar.mouseDown(with: press(.leftMouseDown, 3))
        bar.mouseUp(with: press(.leftMouseUp, 3.1))
        #expect(window.homeScene == .home && !switcher.isShown)
    }

    @Test("The window asks for the wallpaper when a session opens, comes back, and when the phone's colours change")
    func wallpaper() {
        func asked() -> Int { session.askedScreen.filter { if case .wallpaper(let ask) = $0 { ask.known == 7 } else { false } }.count }
        window.wallpaperNumber = { 7 }
        var came: [PhoneWallpaper] = []
        window.onWallpaper = { came.append($0) }
        window.received(.reconnecting)
        window.received(.live)
        #expect(asked() == 1)
        for arrow in [1, 1, 2] as [UInt32] { window.received(.screen(.style(PhoneStyle(textScale: 100, batteryPercent: true, backArrow: arrow, backDisc: 0)))) }
        #expect(asked() == 2)
        window.received(.screen(.wallpaper(PhoneWallpaper(number: 7, changed: false, jpeg: Data()))))
        window.received(.screen(.wallpaper(PhoneWallpaper(number: 8, changed: true, jpeg: Data([1])))))
        #expect(came.map(\.number) == [8])
    }

    @Test("The app that the user throws away is not there after the App Switcher closes")
    func ends() async throws {
        try openMail()
        #expect(await mainEventually { window.homeScene == .app })
        window.toggleSwitcher()
        try answer(["Mail", "Maps"])
        switcher.model.end(0)
        #expect(window.homeScene == .home && window.lastApp == nil && switcher.isShown)
        switcher.close(.back)
        #expect(!home.isHidden && window.surface.isHidden && stage.state == .empty && home.blurAmount == 0)
    }

    @Test("An app that closes itself lands on Home, and late news about an app on its way out does not bring it back")
    func news() async throws {
        try openMail()
        #expect(await mainEventually { window.homeScene == .app })
        let homes = session.homes.count
        window.received(.screen(.front(Parts.home)))
        #expect(window.homeScene == .home && session.homes.count == homes && !home.isHidden)
        try openMail()
        #expect(await mainEventually { window.homeScene == .app })
        window.homeBar(.ended(.home))
        front("Mail", task: 11)
        #expect(window.homeScene == .home)
        window.received(.screen(.front(Parts.home)))
        try await Task.sleep(for: .milliseconds(1700))
        #expect(window.homeScene == .home)
        // Nobody opened this one here.
        front("Maps", task: 12)
        #expect(window.homeScene == .app && window.lastApp == "com.example.maps")
    }

    @Test("Home is blurred while the window changes its size")
    func resizes() {
        home.clock.isManual = true
        window.window.setContentSize(CGSize(width: 300, height: 700))
        window.window.contentView?.layoutSubtreeIfNeeded()
        window.deskWindowResized()
        home.clock.advance(1)
        #expect(home.blurAmount == 1)
        window.sendDisplaySize()
        home.clock.advance(3)
        #expect(home.blurAmount == 0)
    }

    @Test("A helper without the app catalog gives the phone's own Home")
    func older() {
        window.received(.noApps)
        #expect(!window.isMacHomeActive && home.isHidden && !window.surface.isHidden)
    }

    @Test("Search opens the app list with the keyboard in its field")
    func search() async throws {
        try openMail()
        #expect(await mainEventually { window.homeScene == .app })
        window.perform(.search)
        #expect(window.homeScene == .home && home.hasOverlay && (window.window.firstResponder as? NSTextView)?.delegate === home.list.field)
    }
}
