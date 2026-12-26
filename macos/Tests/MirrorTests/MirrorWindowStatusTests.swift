import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// What a window does with the events of its session. No window goes on screen.
@MainActor
@Suite("Window states")
struct MirrorWindowStatusTests {
    final class FakeSession: WindowSession, @unchecked Sendable {
        var onPicture: (@Sendable (CVPixelBuffer) -> Void)?
        var onEvent: (@Sendable (WindowSessionEvent) -> Void)?
        let followsPhone: Bool
        private let lock = NSLock()
        private var started: [String?] = []
        var starts: [String?] { lock.withLock { started } }
        private(set) var stops = 0
        private(set) var sent: [Data] = []

        let hasHome: Bool
        let hasTasks: Bool
        let hasApps: Bool
        private(set) var askedApps: [AppRequest] = []
        func ask(_ request: AppRequest) { askedApps.append(request) }
        private(set) var asked: [TaskRequest] = []
        private(set) var askedScreen: [ScreenRequest] = []
        func ask(_ request: ScreenRequest) { askedScreen.append(request) }
        private(set) var resizes: [ResizeDisplay] = []
        func resize(_ size: ResizeDisplay) { resizes.append(size) }
        func ask(_ request: TaskRequest) { asked.append(request) }
        /// The number of messages sent before each `openHome`.
        private(set) var homes: [Int] = []

        init(followsPhone: Bool, hasHome: Bool = false, hasTasks: Bool = false, hasApps: Bool = false) {
            self.hasTasks = hasTasks
            self.hasApps = hasApps
            self.followsPhone = followsPhone
            self.hasHome = hasHome
        }
        func openHome() { homes.append(sent.count) }
        private(set) var pauses: [Bool] = []
        func pauseVideo(_ isPaused: Bool) { pauses.append(isPaused) }
        /// Runs at the beginning of `start`.
        var beforeStart: (@Sendable () async -> Void)?
        func start(_ config: NativeMirrorConfig, on phone: PhoneEndpoint, app: String?) async throws {
            await beforeStart?()
            lock.withLock { started.append(app) }
        }
        func stop() { stops += 1 }
        func sendControl(_ message: Data) { sent.append(message) }
        /// False: the helper is older than 1.13.
        var knowsBack = false
        private(set) var backs: [BackGesture] = []
        func trackpad(_ step: TrackpadStep, old: [Data]) {
            if knowsBack, case .back(let step) = step { backs.append(step) } else { old.forEach(sendControl) }
        }
    }

    private let usb = PhoneEndpoint(serial: "SER1", transport: .usb, model: "Fake")
    private let wifi = PhoneEndpoint(serial: "SER2", transport: .wifi, model: "Fake")

    private func window(_ session: FakeSession) -> MirrorWindowController {
        let app = PhoneApp(name: "App", package: "com.example.app", isSystem: false)
        let window = MirrorWindowController(
            phone: usb, adbPath: "/usr/bin/false", serverPath: "", mode: .defaultDesk, app: app, session: session)
        window.sizeDeskWindow()
        window.startSession()
        return window
    }

    @Test("Each state has its text, and only a break covers the picture")
    func texts() {
        #expect(WindowStatus.connecting(.usb).overlay == "Connecting over USB...")
        #expect(WindowStatus.connecting(.wifi).overlay == "Connecting over Wi-Fi...")
        #expect(WindowStatus.live.overlay == nil && WindowStatus.live.subtitle == "")
        #expect(WindowStatus.weak.overlay == nil && WindowStatus.weak.subtitle == "Weak signal")
        #expect(WindowStatus.reconnecting.overlay == "Reconnecting")
        #expect(WindowStatus.lost.overlay == "Phone disconnected. Reconnecting...")
    }

    @Test("Weak and reconnecting keep the picture and the window as they are")
    func keepsPicture() async throws {
        let session = FakeSession(followsPhone: true)
        let window = window(session)
        #expect(await linkEventually { await session.starts == ["com.example.app"] })
        window.received(.size(CGSize(width: 630, height: 1140)))
        window.received(.display(7))
        window.received(.live)
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &made)
        session.onPicture?(try #require(made))
        let (frame, picture) = (window.window.frame, window.surface.layer?.contents as AnyObject?)
        #expect(picture != nil)

        for (event, status) in [(WindowSessionEvent.weak, WindowStatus.weak), (.reconnecting, .reconnecting), (.live, .live)] {
            window.received(event)
            #expect(window.status == status)
            #expect(window.window.subtitle == status.subtitle)
            #expect(window.window.frame == frame)
            #expect(window.surface.layer?.contents as AnyObject? === picture)
            #expect(!window.closing && session.stops == 0)
        }
        #expect(session.starts.count == 1)
    }

    @Test("After a break the app opens again only on a new display")
    func newDisplay() async {
        let session = FakeSession(followsPhone: true)
        let window = window(session)
        let open = ScrcpyControlEncoder.startApp(packageName: "com.example.app")
        window.received(.display(7))
        window.received(.live)
        for (display, expected) in [(7, 0), (8, 1), (8, 1)] {
            window.received(.reconnecting)
            window.received(.display(display))
            window.received(.live)
            #expect(session.sent.count { $0 == open } == expected)
        }
        #expect(window.displayID == 8)
    }

    @Test("A session that follows the phone is restarted only after it ended")
    func restarts() async {
        let session = FakeSession(followsPhone: true)
        let window = window(session)
        #expect(await linkEventually { await session.starts.count == 1 })
        window.received(.live)
        window.use(wifi)
        window.restartIfLost()
        #expect(window.status == .live && window.phone == wifi)
        window.received(.ended("the phone did not come back"))
        #expect(window.status == .lost && session.stops == 1)
        window.use(usb)
        #expect(window.status == .lost)
        window.restartIfLost()
        #expect(window.status == .connecting(.usb))
        #expect(await linkEventually { await session.starts.count == 2 })
    }

    @Test("A window that closes around the start of its session leaves none running")
    func closesAtStart() async {
        let (early, late) = (FakeSession(followsPhone: true), FakeSession(followsPhone: true))
        window(early).windowWillClose(Notification(name: NSWindow.willCloseNotification))
        let (isStarting, isClosed) = (LinkBox(false), LinkBox(false))
        late.beforeStart = {
            isStarting.value = true
            _ = await linkEventually { isClosed.value }
        }
        let window = window(late)
        #expect(await linkEventually { isStarting.value })
        window.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        #expect(late.stops == 1 && late.starts.isEmpty)
        isClosed.value = true
        #expect(await linkEventually { await late.starts.count == 1 && late.stops == 2 })
        #expect(early.starts.isEmpty)
    }

    @Test("Over adb, another serial starts a new session, as before")
    func adb() async {
        let session = FakeSession(followsPhone: false)
        let window = window(session)
        window.received(.live)
        window.use(usb)
        #expect(window.status == .live)
        window.use(wifi)
        #expect(window.status == .connecting(.wifi))
        #expect(await linkEventually { await session.starts.count == 2 })
    }

    @Test("Sizes that follow each other fast reach the phone as one, and a break repeats the last")
    func resize() async throws {
        let session = FakeSession(followsPhone: true)
        let window = window(session)
        window.received(.display(7))
        window.received(.live)
        for width in [450, 480, 500] {
            window.window.setContentSize(ChromeEdges.pill.window(for: CGSize(width: width, height: 700)))
            window.deskWindowResized()
        }
        let last = ResizeDisplay(width: 750, height: 1050, dpi: 240)
        #expect(await linkEventually { session.resizes == [last] })
        try await Task.sleep(for: .milliseconds(200))
        #expect(session.resizes == [last])
        window.received(.reconnecting)
        window.received(.live)
        #expect(session.resizes == [last, last])
    }

    @Test("A size chosen while the session starts reaches the phone once it runs")
    func resizeAtStart() async {
        let session = FakeSession(followsPhone: true)
        let window = window(session)
        window.window.setContentSize(ChromeEdges.pill.window(for: CGSize(width: 500, height: 700)))
        window.received(.live)
        #expect(session.resizes == [ResizeDisplay(width: 750, height: 1050, dpi: 240)])
    }

    @Test("A window uses adb unless it is given another session")
    func defaultSession() {
        let window = MirrorWindowController(phone: usb, adbPath: "/usr/bin/false", serverPath: "", mode: .defaultDesk)
        #expect(window.session is ScrcpyWindowSession)
    }
}
