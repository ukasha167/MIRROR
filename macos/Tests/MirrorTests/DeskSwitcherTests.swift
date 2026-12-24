import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The Recents button of a desk window. No window goes on screen.
@MainActor
@Suite("App Switcher in a desk window", .timeLimit(.minutes(1)))
struct DeskSwitcherTests {
    private typealias FakeSession = MirrorWindowStatusTests.FakeSession

    private func window(_ session: FakeSession) -> MirrorWindowController {
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "SER1", transport: .usb, model: "Fake"), adbPath: "/usr/bin/false",
            serverPath: "", mode: .defaultDesk, session: session)
        window.startSession()
        window.received(.live)
        window.received(.display(7))
        return window
    }

    /// Answers the last list with these apps.
    private func answer(_ window: MirrorWindowController, _ session: FakeSession, _ names: [String]) throws {
        guard case .list(let list) = try #require(session.asked.last) else {
            Issue.record("asked \(session.asked)")
            return
        }
        for (index, name) in names.enumerated() {
            window.received(.task(SwitcherSamples.info(UInt32(10 + index), name, visible: index == 0, request: list.request)))
        }
        window.received(.task(.list(TaskList(request: list.request, outcome: .done, count: UInt8(names.count), detail: ""))))
    }

    @Test("Recents opens the cards and closes them. The one that is chosen comes back after a reconnect")
    func recents() throws {
        let session = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
        let window = window(session)
        let switcher = try #require(window.switcher)
        #expect(window.deskHandles(.recents))
        try answer(window, session, ["Mail", "Maps"])
        #expect(!switcher.isHidden && window.window.firstResponder === switcher)
        #expect(window.deskHandles(.recents))
        #expect(switcher.model.state == .closed && window.window.firstResponder === window.surface)

        _ = window.deskHandles(.recents)
        try answer(window, session, ["Mail", "Maps"])
        switcher.model.choose(1)
        #expect(window.lastApp == "com.example.maps")
        _ = window.deskHandles(.recents)
        try answer(window, session, ["Maps", "Mail"])
        switcher.model.end(0)
        #expect(window.lastApp == nil && session.homes.count == 1)
        // Mirror Home comes to the front when nothing is left.
        switcher.model.end(0)
        #expect(session.homes.count == 2 && switcher.model.state == .closed)
    }

    @Test("An app from the dock closes the switcher, which would cover it")
    func dock() throws {
        let session = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
        let window = window(session)
        _ = window.deskHandles(.recents)
        try answer(window, session, ["Mail", "Maps"])
        // What `launch` does, without its note in the user's defaults.
        window.apps.launcherShown = false
        window.apps.open(PhoneApp(name: "Bank", package: "com.example.bank", isSystem: false))
        #expect(window.switcher?.model.state == .closed && window.window.firstResponder === window.surface)
        #expect(session.sent.last == ScrcpyControlEncoder.startApp(packageName: "com.example.bank"))
    }

    @Test("Escape in the toolbar gives the keyboard to an open switcher, not to the phone behind it")
    func toolbar() throws {
        let session = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
        let window = window(session)
        func press(_ characters: String, _ code: UInt16) throws {
            window.window.firstResponder?.keyDown(with: try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)))
        }
        _ = window.deskHandles(.recents)
        try answer(window, session, ["Mail", "Maps"])
        window.perform(.toolbar)
        #expect(window.chrome.toolbar.hasFocus)
        try press("", 53)
        #expect(window.window.firstResponder === window.switcher && window.switcher?.model.state == .open)
        let sent = session.sent.count
        try press("x", 7)
        #expect(session.sent.count == sent)
        // The next Escape closes the switcher, and the phone has the keyboard again.
        try press("", 53)
        #expect(window.window.firstResponder === window.surface)
    }

    @Test("Home, a new display and a lost phone close the switcher")
    func closes() throws {
        let session = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
        let window = window(session)
        let model = try #require(window.switcher).model
        for close in [{ _ = window.deskHandles(.home) }, { window.received(.display(8)) }, { window.apps.launcherShown = true }] {
            _ = window.deskHandles(.recents)
            try answer(window, session, ["Mail"])
            #expect(model.state == .open)
            close()
            #expect(model.state == .closed)
        }
        window.received(.reconnecting)
        let asked = session.asked.count
        _ = window.deskHandles(.recents)
        #expect(session.asked.count == asked && model.state == .closed)
    }

    @Test("A phone that cannot do it gets the older list over adb, until the next session")
    func fallsBack() async throws {
        let session = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
        let window = window(session)
        _ = window.deskHandles(.recents)
        window.received(.noTasks)
        #expect(await mainEventually { window.apps.overview != nil })
        _ = window.deskHandles(.recents)
        #expect(window.apps.overview == nil && session.asked.count == 1)
        window.startSession()
        #expect(!window.lacksTasks)
    }

    @Test("Over adb the older list shows as before")
    func overAdb() async {
        let session = FakeSession(followsPhone: false)
        let window = window(session)
        #expect(window.switcher == nil && window.deskHandles(.recents))
        #expect(await mainEventually { window.apps.overview != nil })
        #expect(session.asked.isEmpty)
    }
}
