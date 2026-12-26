import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// What the Dock app's window does with news about the phone's screen. No window goes on screen.
@MainActor
@Suite("The phone's screen in the window", .timeLimit(.minutes(1)))
struct ScreenWindowTests {
    private typealias FakeSession = MirrorWindowStatusTests.FakeSession
    private typealias Parts = ScreenPartsTests
    private let session = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
    private let window: MirrorWindowController

    init() {
        window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "", serverPath: "", mode: .defaultDesk,
            phoneShape: true, phoneSize: CGSize(width: 411, height: 891), isMain: true, session: session)
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        window.sizeDeskWindow()
        window.surface.reducesMotion = { false }
        window.startSession()
        window.received(.live)
    }

    private var spaces: [ReserveBars] { session.askedScreen.compactMap { if case .reserveBars(let bars) = $0 { bars } else { nil } } }

    @Test("Each session and each new size asks for space, in the pixels of that size")
    func space() throws {
        #expect(spaces.count == 1)
        guard case .desk(_, _, let dpi) = window.currentMode else { return }
        #expect(spaces.last == PhoneBars().request(dpi: dpi))
        window.sendDisplaySize()
        #expect(spaces.count == 2 && session.resizes.count == 1)
        window.phoneLearned(name: nil, size: nil, hole: PhoneLook.Hole(x: 187, y: 0, width: 41, height: 70), resizes: false)
        #expect(spaces.count == 3 && spaces.last?.top == PhoneBars(hole: PhoneLook.Hole(x: 187, y: 0, width: 41, height: 70)).request(dpi: dpi).top)
    }

    @Test("A covered window pauses the video after a while, not for a moment, and not before the first picture")
    func covered() async {
        var isCovered = true
        window.isCovered = { isCovered }
        window.coverTime = 0.02
        window.coverChanged()
        #expect(window.coverWork == nil)
        window.firstPictureCame()
        #expect(await mainEventually { session.pauses == [true] })
        isCovered = false
        window.coverChanged()
        #expect(session.pauses == [true, false])
        isCovered = true
        window.coverChanged()
        isCovered = false
        window.coverChanged()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(session.pauses == [true, false])
    }

    @Test("An app opened by a tap on Home comes back with the next session. After Home there is none")
    func lastApp() {
        window.received(.screen(.front(Parts.app())))
        #expect(window.lastApp == "com.example.app11")
        window.received(.screen(.front(Parts.home)))
        #expect(window.lastApp == nil)
    }

    @Test("The bars come with the space, and a new session starts without them")
    func bars() throws {
        let overlay = try #require(window.overlay)
        #expect(overlay.statusBar.alphaValue == 0)
        window.received(.screen(Parts.bars))
        window.received(.screen(.front(Parts.app())))
        #expect(overlay.statusBar.alphaValue == 1 && overlay.homeBar.alphaValue == 1 && window.surface.takesBackSwipes)
        window.received(.noBars)
        #expect(overlay.statusBar.alphaValue == 0)
        window.received(.screen(Parts.bars))
        window.received(.ended("gone"))
        window.startSession()
        #expect(overlay.statusBar.alphaValue == 0 && window.screen == ScreenState())
    }

    @Test("The card on a hidden screen goes back without a key, and opens the app on the phone")
    func card() throws {
        window.received(.screen(.front(Parts.app())))
        window.seen(PictureGlance(isBlack: true))
        #expect(session.askedScreen.last == .checkHidden && window.overlay?.card == nil)
        window.received(.screen(.hidden(HiddenResult(task: 11, hidden: true))))
        let card = try #require(window.overlay?.card)
        #expect(card.rootView.app == "App 11")
        let keys = session.sent.count
        card.rootView.back()
        #expect(session.askedScreen.last == .goBack && session.sent.count == keys)
        card.rootView.openOnPhone()
        #expect(session.askedScreen.last == .openOnPhone(OpenOnPhone(task: 11)) && window.lastApp == nil)
        window.seen(PictureGlance())
        #expect(window.overlay?.card == nil)
    }

    @Test("An app that asks for a fingerprint says so in the window, instead of the card on a hidden screen, until it is over")
    func confirms() {
        window.received(.screen(.confirm(ConfirmOnPhone(asks: true))))
        window.received(.screen(.front(Parts.app())))
        #expect(window.overlay?.confirm == nil)
        window.seen(PictureGlance(isBlack: true))
        window.received(.screen(.hidden(HiddenResult(task: 11, hidden: true))))
        window.received(.screen(.confirm(ConfirmOnPhone(asks: true))))
        #expect(window.overlay?.confirm?.rootView.app == "App 11" && window.overlay?.card == nil)
        window.received(.screen(.confirm(ConfirmOnPhone(asks: false))))
        #expect(window.overlay?.confirm == nil && window.overlay?.card != nil)
        window.received(.screen(.confirm(ConfirmOnPhone(asks: true))))
        window.received(.screen(.front(Parts.home)))
        #expect(window.overlay?.confirm == nil && !window.screen.confirms)
    }

    @Test("A swipe back presses Back where keys work, and not where they are dropped")
    func swipe() throws {
        window.received(.screen(.front(Parts.app())))
        window.backSwipe(.moved(fromLeft: true, distance: 70, y: 200, goesBack: true))
        #expect(window.overlay?.arrow.isShown == true)
        window.backSwipe(.ended(goesBack: false))
        #expect(session.sent.isEmpty && window.overlay?.arrow.isShown == false)
        window.backSwipe(.ended(goesBack: true))
        #expect(session.sent.count == 2)
        window.seen(PictureGlance(isBlack: true))
        window.received(.screen(.hidden(HiddenResult(task: 11, hidden: true))))
        window.backSwipe(.ended(goesBack: true))
        #expect(session.sent.count == 2 && session.askedScreen.last == .goBack)
    }

    // MARK: - The way Home

    /// The app is on screen, and Home was seen before it.
    private func openApp() throws {
        window.surface.isHidden = false
        window.hasPicture = true
        let home = try #require(window.watch?.home)
        home.front(isHome: true, at: 0)
        home.looked(try MirrorFrameSinkTests.picture(moved: true), try #require(PictureSample(try MirrorFrameSinkTests.picture(moved: true))), at: 0)
        home.front(isHome: false, at: 1)
        window.received(.screen(.front(Parts.app())))
        window.surface.frames.submit(pixelBuffer: try MirrorFrameSinkTests.picture())
    }

    @Test("An app dragged up goes Home, and comes back when the hand lets go early")
    func drag() async throws {
        try openApp()
        let homes = session.homes.count
        window.homeBar(.moved(CGVector(dx: 0, dy: 50)))
        #expect(window.isAppMoved && !window.wall.isHidden && window.surface.layer?.transform.m11 ?? 1 < 1)
        window.homeBar(.ended(.nothing))
        #expect(!window.isAppMoved && window.surface.layer?.transform.m11 == 1 && session.homes.count == homes)
        window.homeBar(.moved(CGVector(dx: 0, dy: 200)))
        window.homeBar(.ended(.home))
        #expect(session.homes.count == homes + 1 && window.isLeaving && window.surface.layer?.opacity == 0)
        #expect(await linkEventually { await !window.isLeaving })
        #expect(window.surface.layer?.opacity == 1 && window.wall.isHidden && window.surface.layer?.transform.m11 == 1)
    }

    @Test("After the way Home the old app never shows: the blurred Home stays until the phone's picture is Home")
    func noOldApp() async throws {
        try openApp()
        // Longer than the test on a busy Mac.
        window.homeWait = (60, 60)
        // A click takes the same way.
        window.homeBar(.ended(.home))
        #expect(await linkEventually { await !window.isLeaving })
        #expect(window.surface.frames.isBlurred)
        // The end of a resize, or a connection that is good again.
        window.surface.releasePicture()
        window.surface.releasePicture(at: CGSize(width: 64, height: 64))
        #expect(window.surface.frames.isBlurred)
        window.surface.frames.submit(pixelBuffer: try MirrorFrameSinkTests.picture())
        #expect(window.surface.frames.isBlurred)
        window.received(.screen(.front(Parts.home)))
        #expect(window.surface.frames.isBlurred)
        window.surface.frames.submit(pixelBuffer: try MirrorFrameSinkTests.picture(moved: true))
        #expect(!window.surface.frames.isBlurred)
    }

    @Test("Home that never comes does not leave the window blurred")
    func limit() async throws {
        try openApp()
        window.homeBar(.ended(.home))
        #expect(await linkEventually { await window.isWayHomeOver })
        #expect(!window.surface.frames.isBlurred)
    }

    @Test("On Home nothing near the bar reaches the phone: a rest opens the switcher, a drag up and a click are the Home key")
    func homeOnHome() throws {
        window.received(.screen(Parts.bars))
        window.received(.screen(.front(Parts.home)))
        window.surface.videoSize = CGSize(width: 1080, height: 2340)
        let homes = session.homes.count
        window.homeBar(.moved(CGVector(dx: 0, dy: 60)))
        window.homeBar(.ended(.nothing))
        #expect(!window.isAppMoved && window.wall.isHidden && session.homes.count == homes)
        window.homeBar(.moved(CGVector(dx: 0, dy: 160)))
        window.homeBar(.rested)
        #expect(window.switcher?.model.state == .loading)
        window.homeBar(.ended(.recents))
        #expect(window.switcher?.model.state == .loading && session.homes.count == homes)
        window.switcher?.model.close()
        window.homeBar(.ended(.home))
        #expect(session.homes.count == homes + 1)
        // A scroll over the bar, and a click in the strip beside it.
        let scroll = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -40, wheel2: 0, wheel3: 0))
        let bar = try #require(window.overlay?.homeBar)
        bar.onScroll(try #require(NSEvent(cgEvent: scroll)))
        #expect(session.sent.isEmpty)
        bar.frame = CGRect(x: 0, y: 0, width: 338, height: 18)
        #expect(bar.hitTest(CGPoint(x: 5, y: 9)) === bar)
        window.received(.screen(.front(Parts.app())))
        #expect(bar.hitTest(CGPoint(x: 5, y: 9)) == nil && bar.hitTest(CGPoint(x: 169, y: 9)) === bar)
    }

    @Test("The last app that ends in the switcher is not seen again")
    func lastCard() throws {
        try openApp()
        let model = try #require(window.switcher?.model)
        model.ask = { [session] in session.ask($0) }
        model.open()
        guard case .list(let list)? = session.asked.last else { return #expect(Bool(false)) }
        model.received(.info(TaskInfo(request: list.request, task: 11, app: "com.example.app11", label: "App 11", visible: true, hasPicture: false)))
        model.received(.list(TaskList(request: list.request, outcome: .done, count: 1, detail: "")))
        model.end(0)
        #expect(model.state == .closed && window.surface.frames.isBlurred && session.homes.count >= 1)
    }

    @Test("An app that moves to the phone leaves a message, and Use Here brings it back")
    func inUse() async throws {
        try openApp()
        window.watch?.came(try MirrorFrameSinkTests.picture())
        #expect(await linkEventually { await window.watch?.blurredPicture != nil })
        // The display is black as the app leaves it.
        window.surface.frames.submit(pixelBuffer: try MirrorFrameSinkTests.empty())
        window.received(.screen(.appOnPhone(AppOnPhone(task: 11, app: "com.example.app11", label: "Music", icon: Data()))))
        #expect(Self.brightness(window.overlay?.inUse?.view.picture) > 20)
        window.received(.screen(.front(Parts.home)))
        let message = try #require(window.overlay?.inUse?.view.content)
        #expect(message.title == "Music in Use" && message.text.contains("Pixel 7 Pro"))
        message.useHere()
        guard case .command(let command)? = session.asked.last else { return #expect(Bool(false)) }
        #expect(command.task == 11 && command.action == .bringToFront)
        window.received(.screen(.front(Parts.app())))
        #expect(window.overlay?.inUse == nil)
        // Home takes the message away as well.
        window.received(.screen(.appOnPhone(AppOnPhone(task: 11, app: "", label: "", icon: Data()))))
        window.received(.screen(.front(Parts.home)))
        #expect(window.overlay?.inUse?.view.content.title == "App in Use")
        window.homeBar(.ended(.home))
        #expect(window.overlay?.inUse == nil && window.screen.away == nil)
    }

    /// 0 to 255, of the point in the middle.
    private static func brightness(_ image: CGImage?) -> Int {
        guard let image, let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let point = context.data?.assumingMemoryBound(to: UInt8.self) else { return 0 }
        return max(Int(point[0]), Int(point[1]), Int(point[2]))
    }

    // MARK: - Clicks near the edge

    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat = 200) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: 0,
                                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    @Test("A click at the edge reaches the phone late but whole, a flat drag inwards does not, and a long press does")
    func clicks() async throws {
        let sent = LinkBox<[Data]>([])
        let swipes = LinkBox<[BackSwipe]>([])
        let view = MirrorSurfaceView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        view.videoSize = CGSize(width: 1080, height: 2160)
        view.onControl = { message in sent.edit { $0.append(message) } }
        view.onBackSwipe = { swipe in swipes.edit { $0.append(swipe) } }
        /// The second byte of a touch: 0 down, 1 up, 2 move.
        func actions() -> [UInt8] { sent.value.map { $0[1] } }

        view.mouseDown(with: try mouse(.leftMouseDown, 10))
        #expect(actions() == [0])
        view.mouseUp(with: try mouse(.leftMouseUp, 10))
        view.takesBackSwipes = true
        sent.edit { $0 = [] }
        view.mouseDown(with: try mouse(.leftMouseDown, 10))
        #expect(actions().isEmpty)
        view.mouseUp(with: try mouse(.leftMouseUp, 10))
        #expect(actions() == [0, 1] && swipes.value.isEmpty)

        sent.edit { $0 = [] }
        view.mouseDown(with: try mouse(.leftMouseDown, 10))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 80))
        view.mouseUp(with: try mouse(.leftMouseUp, 80))
        #expect(actions().isEmpty && swipes.value.last == .ended(goesBack: true) && swipes.value.count == 2)

        view.mouseDown(with: try mouse(.leftMouseDown, 10))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 12, 260))
        view.mouseUp(with: try mouse(.leftMouseUp, 12, 260))
        #expect(actions() == [0, 2, 1] && swipes.value.count == 2)

        sent.edit { $0 = [] }
        view.mouseDown(with: try mouse(.leftMouseDown, 10))
        #expect(await linkEventually { sent.value.count == 1 })
        view.mouseUp(with: try mouse(.leftMouseUp, 10))
        #expect(actions() == [0, 1])
    }
}

private extension MirrorWindowController {
    var isWayHomeOver: Bool { !isLeaving && homeLimit == nil }
}
