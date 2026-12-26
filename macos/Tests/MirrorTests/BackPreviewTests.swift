import AppKit
import CoreVideo
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The previous screen that the Mac draws during a swipe back. No window goes on screen.
@MainActor
@Suite("The screen before, during a swipe back", .timeLimit(.minutes(1)))
struct BackPreviewTests {
    private let session = MirrorWindowStatusTests.FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
    private let window: MirrorWindowController
    private let task: UInt32

    init() throws {
        window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "", serverPath: "", mode: .defaultDesk,
            phoneShape: true, phoneSize: CGSize(width: 411, height: 891), isMain: true, session: session)
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        window.sizeDeskWindow()
        window.surface.reducesMotion = { false }
        window.startSession()
        window.received(.live)
        window.received(.screen(.front(ScreenPartsTests.app())))
        session.knowsBack = true
        task = try #require(window.screen.front?.task)
        try #require(window.overlay).preview.clock.isManual = true
    }

    private var preview: BackPreviewView { window.overlay!.preview }

    private func picture(width: Int = 64) -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, 128, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &made)
        return made!
    }

    private func depth(_ screens: UInt16) { window.received(.screen(.depth(AppDepth(task: task, screens: screens)))) }
    private func leads(_ previous: Bool) { window.received(.screen(.backTarget(BackTarget(task: task, previousScreen: previous)))) }
    private func move(_ distance: CGFloat) { window.backSwipe(.moved(fromLeft: true, distance: distance, y: 100, goesBack: distance >= 16)) }

    /// A click on the first screen of the app opens a second one.
    private func openSecondScreen(width: Int = 64) {
        depth(1)
        window.surface.frames.submit(pixelBuffer: picture())
        window.surface.onInput()
        depth(2)
        window.surface.frames.submit(pixelBuffer: picture(width: width))
    }

    @Test("Both screens show during the swipe, until the phone has gone back")
    func shows() {
        openSecondScreen()
        move(20)
        #expect(preview.state == .empty)
        leads(true)
        #expect(preview.state == .held && !preview.isHidden)
        move(200)
        window.backSwipe(.ended(goesBack: true))
        #expect(preview.state == .leaving && session.backs.last?.action == .end)
        preview.clock.advance(3)
        #expect(preview.state == .covering)
        window.surface.onInput()
        #expect(preview.state == .empty && preview.isHidden)
    }

    @Test("A swipe that is taken back puts the screen back")
    func takenBack() {
        openSecondScreen()
        move(20)
        leads(true)
        window.backSwipe(.ended(goesBack: false))
        #expect(preview.state == .returning)
        preview.clock.advance(3)
        #expect(preview.state == .empty && session.sent.isEmpty)
    }

    @Test("The phone's answer comes after a quick swipe")
    func quick() {
        openSecondScreen()
        move(60)
        window.backSwipe(.ended(goesBack: true))
        leads(true)
        #expect(preview.state == .leaving)
    }

    @Test("Only the arrow when Back leads elsewhere, or no fitting picture is there")
    func arrowOnly() {
        openSecondScreen()
        move(20)
        leads(false)
        #expect(preview.state == .empty)
        window.backSwipe(.ended(goesBack: false))
        openSecondScreen(width: 96)
        move(20)
        leads(true)
        #expect(preview.state == .empty)
    }

    @Test("Each screen has the picture from before the click that covered it")
    func history() {
        var history = ScreenHistory<String>()
        history.pressed(7, "unknown")
        history.changed(7, screens: 2)
        #expect(history.previous(of: 7) == nil)
        history.pressed(7, "second")
        history.changed(7, screens: 3)
        #expect(history.previous(of: 7) == "second")
        history.pressed(7, "third")
        history.changed(7, screens: 4)
        #expect(history.previous(of: 7) == "third")
        history.changed(7, screens: 3)
        #expect(history.previous(of: 7) == "second")
        // Another app's click says nothing about this one.
        history.changed(8, screens: 1)
        history.pressed(7, "third")
        history.changed(8, screens: 2)
        #expect(history.previous(of: 8) == nil)
    }

    @Test("Old pictures go")
    func most() {
        var history = ScreenHistory<Int>()
        history.changed(1, screens: 1)
        for screen in 1...20 {
            history.pressed(1, screen)
            history.changed(1, screens: screen + 1)
        }
        for screen in (13...20).reversed() {
            #expect(history.previous(of: 1) == screen)
            history.changed(1, screens: screen)
        }
        #expect(history.previous(of: 1) == nil)
    }
}
