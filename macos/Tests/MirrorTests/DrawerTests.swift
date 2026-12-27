import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The drawer of the recent files, the toolbar while files move, and the sheet under the menu bar. No window goes on screen.
@MainActor
@Suite("Drawer", .timeLimit(.minutes(1)))
struct DrawerTests {
    private static let screen = CGRect(x: 0, y: 0, width: 1440, height: 860)
    private let center = ShareCenter(transfers: TransferCenter())

    private func window(x: CGFloat, width: CGFloat = 352) -> MirrorWindowController {
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "", serverPath: "", mode: .defaultDesk,
            phoneShape: true, phoneSize: CGSize(width: 457, height: 990), isMain: true,
            session: MirrorWindowStatusTests.FakeSession(followsPhone: true, hasHome: true, hasTasks: true))
        window.findScreen = { _ in Self.screen }
        window.surface.reducesMotion = { false }
        window.connectShare(center)
        window.window.setFrame(CGRect(x: x, y: 40, width: width, height: 782), display: false)
        return window
    }

    /// Opens it with a clock that the test moves.
    private func opened(_ window: MirrorWindowController) throws -> RecentDrawer {
        let drawer = RecentDrawer(center, in: window.chrome)
        drawer.clock.isManual = true
        window.drawer = drawer
        try #require(window.openDrawer(center))
        return drawer
    }

    @Test("It comes out of the right side. The picture and the buttons stay where they are")
    func opens() throws {
        let window = window(x: 200), picture = window.chrome.picture.frame, old = window.window.frame
        let button = try #require(window.chrome.toolbar.button(.shelf))
        func place() -> CGRect {
            window.chrome.layoutSubtreeIfNeeded()
            return button.convert(button.bounds, to: nil)
        }
        let before = place(), drawer = try opened(window)
        #expect(window.chrome.reveal.isShown && window.chrome.toolbar.frame.width == old.width)
        var most: CGFloat = 0
        for _ in 0..<90 {
            drawer.clock.advance(1 / 60)
            most = max(most, window.chrome.toolbar.frame.width)
            #expect(window.chrome.picture.frame == picture && place() == before)
            #expect(window.chrome.toolbar.frame.maxX <= window.window.frame.width)
        }
        // It swings a little over its end.
        #expect(most > old.width + DrawerView.width && window.chrome.toolbar.frame.width == old.width + DrawerView.width)
        #expect(!drawer.clock.runs && window.window.frame.minX == old.minX && window.place != nil)
        window.closeDrawer()
        drawer.clock.advance(2)
        #expect(window.window.frame == old && window.chrome.picture.frame == picture && window.chrome.drawer.isHidden && window.chrome.edges == .sheet)
        window.close()
    }

    @Test("It turns around in the middle, from where it is")
    func turnsAround() throws {
        let window = window(x: 200), drawer = try opened(window), old = window.chrome.picture.frame
        drawer.clock.advance(0.1)
        let half = window.chrome.drawerShown
        #expect(half > 20 && half < DrawerView.width)
        window.closeDrawer()
        #expect(window.chrome.drawerShown == half)
        #expect(window.openDrawer(center) && window.chrome.drawerShown == half)
        drawer.clock.advance(2)
        #expect(window.chrome.drawerShown == DrawerView.width && window.chrome.picture.frame == old)
        window.close()
    }

    @Test("At the right end of the screen the window makes room and goes back, unless the user has moved it")
    func makesRoom() throws {
        let window = window(x: 1080), old = window.window.frame, drawer = try opened(window)
        drawer.clock.advance(2)
        #expect(window.window.frame.minX == 1440 - DrawerView.width - 352)
        window.closeDrawer()
        drawer.clock.advance(2)
        #expect(window.window.frame == old)
        #expect(window.openDrawer(center))
        drawer.clock.advance(2)
        window.window.setFrameOrigin(CGPoint(x: 300, y: 40))
        window.closeDrawer()
        drawer.clock.advance(2)
        #expect(window.window.frame.minX == 300 && window.window.frame.size == old.size)
        window.close()
    }

    @Test("Without room on the screen there is no drawer, and a window that ends shuts it at once")
    func noRoom() throws {
        let wide = window(x: 100, width: 1300)
        #expect(!wide.openDrawer(center) && wide.chrome.edges == .sheet)
        wide.close()
        let window = window(x: 200), old = window.window.frame
        _ = try opened(window)
        window.shutDrawer()
        #expect(window.window.frame == old && window.chrome.edges == .sheet)
        window.close()
    }

    @Test("The toolbar stays while files move")
    func toolbarStays() async throws {
        let window = window(x: 200)
        #expect(!window.chrome.reveal.isShown)
        let job = TransferCenter.Job(name: "a.jpg", toPhone: true, done: 1, total: 100)
        center.transfers.update(job)
        #expect(window.chrome.reveal.isShown)
        window.chrome.reveal.set(.pointer, true)
        window.chrome.reveal.set(.pointer, false)
        try await Task.sleep(for: .milliseconds(200))
        #expect(window.chrome.reveal.isShown)
        center.transfers.end(job.id, isThere: true)
        for _ in 0..<200 where window.chrome.reveal.isShown { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!window.chrome.reveal.isShown)
        window.close()
    }

    @Test("The shadow stays behind the phone close to the menu bar too, where macOS moves windows down")
    func shadow() throws {
        let screen = try #require(NSScreen.main)
        let shadow = PhoneShadow(), phone = CGRect(x: 300, y: screen.frame.maxY - 640, width: 340, height: 600)
        shadow.follow(phone, corner: 40)
        #expect(shadow.constrainFrameRect(shadow.frame, to: screen).insetBy(dx: 48, dy: 48) == phone)
        shadow.follow(phone, corner: 40, room: 200)
        #expect(shadow.frame.width == 340 + 200 + 96 && shadow.frame.minX == 300 - 48)
    }

    @Test("The sheet is under its icon and never over the end of the screen")
    func sheet() {
        let size = CGSize(width: 340, height: 400), screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        func place(_ x: CGFloat) -> CGRect { GlassSheet.place(size, under: CGRect(x: x, y: 876, width: 30, height: 24), on: screen) }
        #expect(place(700) == CGRect(x: 545, y: 470, width: 340, height: 400))
        #expect(place(1400).maxX == 1434 && place(0).minX == 6)
    }
}
