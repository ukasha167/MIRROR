import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The window turns when Android turns the display for an app. No window goes on screen, so it turns at once.
@MainActor
@Suite("The window turns with the app", .timeLimit(.minutes(1)))
struct WindowTurnTests {
    private typealias Parts = ScreenPartsTests
    private let session = MirrorWindowStatusTests.FakeSession(followsPhone: true, hasHome: true, hasTasks: true, hasApps: true)
    private let window: MirrorWindowController
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 860)
    private let upright: CGRect
    private let asked: CGSize

    init() throws {
        window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "", serverPath: "", mode: .defaultDesk,
            phoneShape: true, phoneSize: CGSize(width: 411, height: 891), isMain: true, session: session)
        let screen = self.screen
        window.findScreen = { _ in screen }
        window.scale.phoneDpi = 420
        window.sizeDeskWindow()
        window.surface.reducesMotion = { false }
        window.show(ConnectScreen(ConnectFacts()))
        window.startSession()
        window.hasPicture = true
        window.received(.live)
        window.received(.display(7))
        window.show(nil)
        upright = window.window.frame
        asked = try #require(window.displaySize)
        window.received(.size(asked))
    }

    private func openApp() {
        window.received(.screen(.front(Parts.app())))
        #expect(window.homeScene == .app)
    }

    private var picture: CGSize { window.surface.bounds.size }

    @Test("An app in landscape turns the window, and Home gives the user's own frame back. The phone is asked for nothing")
    func turns() throws {
        openApp()
        window.resizeWork = nil
        let (before, zoom, resizes) = (picture, window.scale.zoom, session.resizes.count)
        window.received(.size(asked.turned))
        #expect(window.isWindowTurned && picture == before.turned && window.scale.zoom == zoom && screen.contains(window.window.frame))
        #expect(window.resizeWork == nil && window.surface.fillsView)
        // The next session and the next start open upright.
        #expect(window.place == WindowPlace(frame: upright, zoom: zoom))
        window.goHome()
        #expect(!window.isWindowTurned && window.window.frame == upright && window.homeScene == .home && session.resizes.count == resizes)
        window.received(.size(asked))
        #expect(window.window.frame == upright && session.resizes.count == resizes)
    }

    @Test("An app that turns back by itself turns the window back, also after the user moved or resized it")
    func turnsBack() throws {
        openApp()
        window.received(.size(asked.turned))
        window.received(.size(asked))
        #expect(!window.isWindowTurned && window.window.frame == upright)
        window.received(.size(asked.turned))
        window.window.setFrameOrigin(CGPoint(x: 10, y: 20))
        window.received(.size(asked))
        #expect(window.window.frame.size == upright.size && window.window.frame != upright)
        window.received(.size(asked.turned))
        let wide = CGSize(width: 640, height: 300)
        window.window.setContentSize(window.chrome.edges.window(for: wide))
        window.sendDisplaySize()
        let now = try #require(window.displaySize)
        window.received(.size(now))
        #expect(window.isWindowTurned && picture == wide)
        window.received(.size(now.turned))
        #expect(!window.isWindowTurned && picture == wide.turned)
    }

    @Test("A late picture of an older size turns nothing, and a tall picture gets as small as the screen needs")
    func sizes() {
        openApp()
        window.received(.size(CGSize(width: 1200, height: 700)))
        #expect(!window.isWindowTurned)
        let small = DisplayTurn.turn(CGSize(width: 1000, height: 600), zoom: 1, in: CGSize(width: 1400, height: 800))
        #expect(small.picture == CGSize(width: 480, height: 800) && small.zoom == 0.8)
        var turn = DisplayTurn()
        turn.asked = CGSize(width: 1000, height: 1006)
        #expect(!turn.isTurned(CGSize(width: 1006, height: 1000)))
        turn.asked = CGSize(width: 1080, height: 2340)
        #expect(turn.isTurned(CGSize(width: 2336, height: 1080)) && !turn.isTurned(CGSize(width: 1080, height: 2336)))
    }

    @Test("Under the Mac's Home the phone may turn as it likes: the window stays, and the display gets its shape again")
    func home() {
        let resizes = session.resizes.count
        window.received(.size(asked.turned))
        #expect(!window.isWindowTurned && window.window.frame == upright && session.resizes.count == resizes + 1)
        window.received(.size(asked))
        #expect(session.resizes.count == resizes + 1)
    }

    @Test("A new session starts upright")
    func newSession() {
        openApp()
        window.received(.size(asked.turned))
        window.received(.ended("gone"))
        window.startSession()
        #expect(!window.isWindowTurned && window.window.frame == upright && window.displaySize == asked)
    }

    @Test("The last upright picture stays until the first one on its side is there")
    func keepsPicture() async throws {
        openApp()
        let tall = try MirrorFrameSinkTests.picture(), wide = try MirrorFrameSinkTests.picture(width: 128)
        let sink = window.surface.frames
        sink.submit(pixelBuffer: tall)
        window.turn.asked = CGSize(width: 64, height: 128)
        window.received(.size(CGSize(width: 128, height: 64)))
        #expect(!window.isWindowTurned && sink.frozen === tall)
        sink.submit(pixelBuffer: wide)
        #expect(sink.frozen === tall && sink.shown === wide)
        #expect(await mainEventually { window.isWindowTurned })
        #expect(sink.frozen == nil && window.turnWork == nil)
        // Android's own turn in the first pictures stays behind a blur, which ends without another picture too.
        #expect(sink.isBlurred)
        #expect(await mainEventually { !sink.isBlurred })
    }

    @Test("An app that starts on its side reaches the window first, and the window turns then")
    func opening() async throws {
        window.homeScene = .opening
        window.stage?.clock.isManual = true
        window.stage?.reducesMotion = { false }
        window.stage?.open(AppLook(package: "com.example.app11"), from: IconPlace(rect: CGRect(x: 40, y: 40, width: 48, height: 48)))
        window.waitForApp(nil)
        window.received(.size(asked.turned))
        #expect(!window.isWindowTurned && window.turn.waits)
        window.received(.screen(.front(Parts.app())))
        window.pending?.hasPicture = true
        window.received(.screen(.front(Parts.app(12))))
        #expect(!window.isWindowTurned)
        window.stage?.clock.advance(3)
        #expect(window.isWindowTurned && window.homeScene == .app && window.stage?.state == .empty)
    }

    @Test("The panel turns the picture as one stiff body and ends in the window's new place")
    func panel() throws {
        let start = TurnPanel.Side(picture: CGRect(x: 500, y: 100, width: 300, height: 650), corner: 40)
        let end = TurnPanel.Side(picture: CGRect(x: 325, y: 275, width: 650, height: 300), corner: 40)
        let panel = TurnPanel(from: start, showing: nil)
        panel.turn(to: end) {}
        let body = try #require(panel.contentView?.layer?.sublayers?.first)
        let place = body.convert(body.bounds, to: body.superlayer).offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
        #expect(abs(place.minX - 325) < 1 && abs(place.minY - 275) < 1 && abs(place.width - 650) < 1 && abs(place.height - 300) < 1)
        // What the phone shows next stands upright and fills it.
        let next = panel.next.convert(CGPoint(x: 0, y: 0), to: body.superlayer), right = panel.next.convert(CGPoint(x: panel.next.bounds.maxX, y: 0), to: body.superlayer)
        #expect(abs(next.y - right.y) < 1 && abs(right.x - next.x - 650) < 1)
        panel.close()
    }
}
