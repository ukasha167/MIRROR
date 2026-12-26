import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The swipe back that the app on the phone follows. No window goes on screen.
@MainActor
@Suite("Swipe back in the app", .timeLimit(.minutes(1)))
struct BackGestureTests {
    private let session = MirrorWindowStatusTests.FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
    private let window: MirrorWindowController

    init() {
        window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "", serverPath: "", mode: .defaultDesk,
            phoneShape: true, phoneSize: CGSize(width: 411, height: 891), isMain: true, session: session)
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        window.sizeDeskWindow()
        window.surface.reducesMotion = { true }
        window.startSession()
        window.received(.live)
        window.received(.screen(.front(ScreenPartsTests.app())))
        session.knowsBack = true
    }

    private func swipe(_ distances: [CGFloat], goesBack: Bool) {
        for distance in distances { window.backSwipe(.moved(fromLeft: true, distance: distance, y: 100, goesBack: distance >= 16)) }
        window.backSwipe(.ended(goesBack: goesBack))
    }

    @Test("The phone gets each step and the end, and no key")
    func follows() {
        swipe([10, 40, 90], goesBack: true)
        #expect(session.backs.map(\.action) == [.begin, .move, .move, .end])
        #expect(session.backs.map(\.goesBack) == [false, true, true, true])
        #expect(session.backs.map(\.progress) == session.backs.map(\.progress).sorted())
        window.received(.screen(.back(BackResult(outcome: .done, detail: ""))))
        #expect(session.sent.isEmpty)
        swipe([10, 40], goesBack: false)
        #expect(session.backs.suffix(3).map(\.action) == [.begin, .move, .stop] && session.sent.isEmpty)
    }

    @Test("When the phone could not go back that way, the Back key follows, once")
    func falls() {
        swipe([40], goesBack: true)
        #expect(session.sent.isEmpty)
        let no = WindowSessionEvent.screen(.back(BackResult(outcome: .notSupported, detail: "no such call")))
        window.received(no)
        #expect(session.sent.count == 2)
        window.received(no)
        #expect(session.sent.count == 2)
    }

    @Test("An older helper gets the Back key at the end, and nothing for a swipe that was taken back")
    func oldHelper() {
        session.knowsBack = false
        swipe([10, 40], goesBack: false)
        #expect(session.sent.isEmpty)
        swipe([10, 40], goesBack: true)
        #expect(session.sent == ScrcpyControlEncoder.tapKeycode(ScrcpyControlEncoder.AndroidKeyCode.back.rawValue))
    }

    @Test("A new session forgets a swipe from before")
    func newSession() {
        window.backSwipe(.moved(fromLeft: true, distance: 40, y: 100, goesBack: true))
        window.startSession()
        #expect(window.back.steps == nil && !window.back.waits)
    }

    @Test("Points become pixels, from the edge where the swipe began")
    func places() {
        var steps = BackSteps(view: CGSize(width: 400, height: 800), display: CGSize(width: 1080, height: 2160), density: 432)
        #expect(steps.ended(goesBack: true) == nil)
        let left = steps.moved(fromLeft: true, distance: 100, y: 200, goesBack: true)
        #expect(left == BackGesture(action: .begin, fromLeft: true, x: 270, y: 540, progress: 16384, goesBack: true))
        let right = steps.moved(fromLeft: false, distance: 500, y: -3, goesBack: false)
        #expect(right == BackGesture(action: .move, fromLeft: false, x: 0, y: 0, progress: 65535, goesBack: false))
        #expect(steps.ended(goesBack: false)?.action == .stop)
    }

    @Test("On a wide display the first 412 dp count for more, and the end is the same")
    func progress() {
        #expect(BackSteps.progress(100, of: 400) == 0.25)
        #expect(BackSteps.progress(100, of: 1000) > 0.18 && BackSteps.progress(1000, of: 1000) == 1)
        #expect(BackSteps.progress(-5, of: 400) == 0 && BackSteps.progress(900, of: 400) == 1 && BackSteps.progress(5, of: 0) == 0)
        let way = stride(from: CGFloat(0), through: 1000, by: 20).map { BackSteps.progress($0, of: 1000) }
        #expect(way == way.sorted())
    }
}
