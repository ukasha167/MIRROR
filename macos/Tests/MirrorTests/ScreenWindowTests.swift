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
        window.phoneLearned(name: nil, size: nil, corner: nil, hole: PhoneLook.Hole(x: 187, y: 0, width: 41, height: 41), resizes: false)
        #expect(spaces.count == 3 && spaces.last?.top == PhoneBars(hole: PhoneLook.Hole(x: 187, y: 0, width: 41, height: 41)).request(dpi: dpi).top)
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

    @Test("A swipe back presses Back where keys work, and not where they are dropped")
    func swipe() throws {
        window.received(.screen(.front(Parts.app())))
        window.backSwipe(.moved(fromLeft: true, distance: 70, y: 200))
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

    @Test("An app dragged up goes Home, stays away until Home is there, and comes back when the hand lets go early")
    func drag() async throws {
        window.received(.screen(.front(Parts.app())))
        let homes = session.homes.count
        window.homeBar(.moved(CGVector(dx: 0, dy: 50)))
        #expect(window.isAppMoved && !window.wall.isHidden && window.surface.layer?.transform.m11 ?? 1 < 1)
        window.homeBar(.ended(.nothing))
        #expect(!window.isAppMoved && window.surface.layer?.transform.m11 == 1 && session.homes.count == homes)
        window.homeBar(.moved(CGVector(dx: 0, dy: 200)))
        window.homeBar(.ended(.home))
        #expect(session.homes.count == homes + 1 && window.surface.layer?.opacity == 0)
        window.received(.screen(.front(Parts.home)))
        #expect(await linkEventually { await window.pictureOpacity == 1 })
        #expect(window.leaving == nil && window.wall.isHidden && window.surface.layer?.transform.m11 == 1)
        // A click has nothing to move.
        window.homeBar(.ended(.home))
        #expect(session.homes.count == homes + 2 && window.leaving == nil)
    }

    @Test("Home that never comes does not leave the window empty")
    func limit() async {
        window.received(.screen(.front(Parts.app())))
        window.homeBar(.moved(CGVector(dx: 0, dy: 200)))
        window.homeBar(.ended(.home))
        #expect(await linkEventually { await window.pictureOpacity == 1 })
        #expect(window.leaving == nil && window.wall.isHidden)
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
    var pictureOpacity: Float? { surface.layer?.opacity }
}
