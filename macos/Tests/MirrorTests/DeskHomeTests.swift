import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// When a desk window opens Mirror Home, and when the Mac draws the launcher. No window goes on screen.
@MainActor
@Suite("Mirror Home in a desk window")
struct DeskHomeTests {
    private typealias FakeSession = MirrorWindowStatusTests.FakeSession
    private let lists = LinkBox(0)
    private let app = PhoneApp(name: "App", package: "com.example.app", isSystem: false)

    private func window(_ session: FakeSession, app: PhoneApp? = nil) -> MirrorWindowController {
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "SER1", transport: .usb, model: "Fake"), adbPath: "/usr/bin/false",
            serverPath: "", mode: .defaultDesk, app: app, session: session)
        window.listApps = { [lists, app = self.app] _, _, _ in
            lists.edit { $0 += 1 }
            return [app]
        }
        window.startSession()
        return window
    }

    private func open(_ window: MirrorWindowController, display: Int = 7) {
        window.received(.live)
        window.received(.display(display))
    }

    @Test("A new display gets Mirror Home once, and the Mac neither draws a launcher nor lists the apps")
    func opensHome() async {
        let session = FakeSession(followsPhone: true, hasHome: true)
        let window = window(session)
        #expect(!window.apps.launcherShown)
        open(window)
        #expect(session.homes == [0] && !window.apps.launcherShown)
        window.received(.weak)
        window.received(.live)
        await Task.yield()
        #expect(session.homes == [0] && lists.value == 0)
    }

    @Test("A resumed display keeps what it shows. A new one gets Mirror Home, or the app that was open")
    func resumes() {
        let session = FakeSession(followsPhone: true, hasHome: true)
        let window = window(session)
        open(window)
        for (display, homes) in [(7, 1), (8, 2)] {
            window.received(.reconnecting)
            open(window, display: display)
            // The real order: the display first, then the picture.
            window.received(.reconnecting)
            window.received(.live)
            #expect(session.homes.count == homes)
        }
        window.open(app)
        window.received(.reconnecting)
        window.received(.display(9))
        window.received(.live)
        #expect(session.homes.count == 2)
        #expect(session.sent.last == ScrcpyControlEncoder.startApp(packageName: app.package))
    }

    @Test("The Home button brings Mirror Home over an app and over the Mac's own screens")
    func homeButton() async {
        let session = FakeSession(followsPhone: true, hasHome: true)
        let window = window(session)
        open(window)
        window.open(app)
        window.apps.launcherShown = true
        #expect(await linkEventually { await window.apps.apps?.count == 1 })
        #expect(window.deskHandles(.home))
        #expect(session.homes == [0, 1] && window.lastApp == nil && !window.apps.launcherShown)
        #expect(lists.value == 1)
    }

    @Test("Without Mirror Home the Mac's launcher takes over, until the next session tries again")
    func fallsBack() async {
        let session = FakeSession(followsPhone: true, hasHome: true)
        let window = window(session)
        let notes = LinkBox<[String]>([])
        window.onStatus = { note in notes.edit { $0.append(note) } }
        open(window)
        window.received(.noHome("no app"))
        #expect(window.apps.launcherShown && notes.value == ["no app"])
        #expect(await linkEventually { await window.apps.apps?.count == 1 })
        window.apps.launcherShown = false
        #expect(window.deskHandles(.home))
        #expect(window.apps.launcherShown && session.homes.count == 1 && lists.value == 1)

        window.received(.ended("gone"))
        window.restartIfLost()
        open(window)
        #expect(session.homes.count == 2 && !window.apps.launcherShown)
    }

    @Test("The Back button, also that of a mouse, sends whole messages one by one: the helper refuses two in one")
    func back() throws {
        let session = FakeSession(followsPhone: true, hasHome: true)
        let window = window(session)
        window.send(.back)
        #expect(session.sent.map(\.count) == [14, 14] && session.sent.map { $0[1] } == [0, 1])
        window.surface.onBackButton?()
        #expect(session.sent.map(\.count) == [14, 14, 14, 14] && session.sent.map { $0[1] } == [0, 1, 0, 1])
    }

    @Test("Over adb the Mac's launcher shows as before, and a window of one app has neither")
    func others() async {
        let adb = FakeSession(followsPhone: false)
        let desk = window(adb)
        #expect(desk.apps.launcherShown && lists.value == 0)
        open(desk)
        #expect(await linkEventually { lists.value == 1 })
        #expect(desk.apps.launcherShown && desk.deskHandles(.home) && adb.homes.isEmpty)

        let solo = FakeSession(followsPhone: true, hasHome: true)
        let soloWindow = window(solo, app: app)
        open(soloWindow)
        #expect(soloWindow.deskHandles(.home) && solo.homes.isEmpty)
    }
}

struct FrontActivityTests {
    @Test("The activity in front is read for one display, not for another")
    func front() {
        let dump = """
        Display #0 (activities from top to bottom):
          * Task{a1 #1 type=home}
        Display #57 (activities from top to bottom):
          * Task{d4 #10 type=standard}
            topResumedActivity=ActivityRecord{d4 u0 dev.mirror.companion/.share.CornerActivity t4}
            * Hist  #0: ActivityRecord{d4 u0 dev.mirror.companion/.share.CornerActivity t10}
          * Task{b2 #9 type=standard}
            topResumedActivity=ActivityRecord{c3 u0 dev.mirror.companion/.home.HomeActivity t9}
          Resumed activities in task display areas (from top to bottom):
        """
        #expect(PhoneApps.front(onDisplay: 57, in: dump) == "dev.mirror.companion/.home.HomeActivity")
        #expect(DeskTasks.parse(dump, displayId: 57).map(\.id) == [9])
        #expect(PhoneApps.front(onDisplay: 0, in: dump) == nil && PhoneApps.front(onDisplay: 5, in: dump) == nil)
    }
}
