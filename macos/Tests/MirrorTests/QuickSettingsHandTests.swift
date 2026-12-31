import AppKit
import SwiftUI
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The hand on Quick Settings: sliders, the swipe that opens it and the push that closes it. No window goes on screen.
@MainActor
@Suite("Quick Settings under the hand", .timeLimit(.minutes(1)))
struct QuickSettingsHandTests {
    private static func state(wifi: UInt8 = 1, brightness: UInt8 = 20, volume: UInt8 = 30) -> QuickSettingsState {
        QuickSettingsState(wifi: wifi, bluetooth: 0, doNotDisturb: 0, flashlight: 0, brightness: brightness, volume: volume)
    }

    /// Two fingers, `up` in points.
    private static func scroll(_ phase: CGScrollPhase?, up: Int32) throws -> NSEvent {
        let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -up, wheel2: 0, wheel3: 0))
        if let phase { event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue)) }
        let made = try #require(NSEvent(cgEvent: event))
        // `hand` turns the sign around for a Mac without natural scrolling.
        guard (Self.up(made) > 0) != (up > 0), up != 0 else { return made }
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(up))
        return try #require(NSEvent(cgEvent: event))
    }

    private static func up(_ event: NSEvent) -> CGFloat { event.scrollingDeltaY * (event.isDirectionInvertedFromDevice ? -1 : 1) }

    private static func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, at time: Double) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: time, windowNumber: 0, context: nil,
                                        eventNumber: 0, clickCount: 1, pressure: 1))
    }

    @Test("What the phone read before a change does not move the slider back, and later its word counts")
    func settles() {
        let model = QuickSettingsModel()
        var time = 100.0
        model.now = { time }
        model.apply(Self.state())
        model.hold(.volume, true)
        model.setSlider(.volume, to: 80)
        time += 60
        model.apply(Self.state(brightness: 40, volume: 30))
        #expect(model.volume == 80 && model.brightness == 40)
        model.hold(.volume, false)
        model.apply(Self.state(volume: 30))
        #expect(model.volume == 80)
        time += 5
        model.apply(Self.state(volume: 76))
        #expect(model.volume == 76)
    }

    @Test("Wi-Fi asks before it goes off, and not before it goes on")
    func wifi() {
        let model = QuickSettingsModel()
        var (asked, sent): ([() -> Void], [UInt8]) = ([], [])
        model.askAboutWifi = { asked.append($0) }
        model.onSet = { _, value in sent.append(value) }
        model.apply(Self.state(wifi: 1))
        model.toggle(.wifi)
        #expect(asked.count == 1 && sent.isEmpty && model.wifi == true)
        asked[0]()
        #expect(sent == [0] && model.wifi == false)
        model.toggle(.wifi)
        #expect(asked.count == 1 && sent == [0, 1])
    }

    @Test("A drag moves the slider from where it is")
    func slider() {
        typealias Slider = QuickSlider<EmptyView>
        #expect(Slider.value(from: 30, moved: -50, height: 100) == 80)
        #expect(Slider.value(from: 30, moved: 90, height: 100) == 0 && Slider.value(from: 30, moved: -90, height: 100) == 100)
    }

    @Test("Two fingers over Quick Settings never reach the app, and a push up closes it")
    func push() throws {
        final class Under: NSView {
            var scrolls = 0
            override func scrollWheel(with event: NSEvent) { scrolls += 1 }
        }
        let under = Under(frame: CGRect(x: 0, y: 0, width: 350, height: 780))
        let host = QuickSettingsHostView(frame: under.bounds)
        under.addSubview(host)
        host.model.onOpenChanged = { [weak host] in host?.setShown($0, animated: false) }
        host.model.open()
        host.scrollWheel(with: try Self.scroll(.began, up: 4))
        host.scrollWheel(with: try Self.scroll(.changed, up: 20))
        #expect(host.model.isOpen && host.model.share < 1 && host.motion.value < 1)
        host.scrollWheel(with: try Self.scroll(.changed, up: 60))
        host.scrollWheel(with: try Self.scroll(.ended, up: 0))
        #expect(!host.model.isOpen && host.model.share == 0 && under.scrolls == 0)
        // Down does nothing.
        host.model.open()
        host.scrollWheel(with: try Self.scroll(.began, up: -4))
        host.scrollWheel(with: try Self.scroll(.changed, up: -60))
        host.scrollWheel(with: try Self.scroll(.ended, up: 0))
        #expect(host.model.isOpen && host.model.share == 1 && under.scrolls == 0)
    }

    /// Quick Settings whose time the test moves.
    private static func still() -> QuickSettingsHostView {
        let host = QuickSettingsHostView(frame: CGRect(x: 0, y: 0, width: 350, height: 1000 * 0.78))
        host.reducesMotion = { false }
        host.clock.isManual = true
        host.model.onOpenChanged = { [weak host] in host?.setShown($0) }
        return host
    }

    @Test("The pieces stay under the hand, and go on from its place and its speed")
    func goesOnFromHand() {
        let host = Self.still(), reach = 780 * HomeView.listReach
        var shares: [CGFloat] = []
        host.onShare = { shares.append($0) }
        host.pull(.moved(reach * 0.3))
        #expect(abs(host.motion.value - 0.3) < 0.001 && abs(host.blur.share - 0.3) < 0.001, "blur and place are one movement")
        host.pull(.ended(goes: true, speed: 600))
        #expect(abs(host.motion.value - 0.3) < 0.001 && abs(host.motion.velocity - 600 / reach) < 0.001)
        host.clock.advance(1)
        #expect(host.motion.value == 1 && !host.isHidden)
        #expect(zip(shares, shares.dropFirst()).allSatisfy { $0 <= $1 + 0.0001 }, "never back, never over the end")
        #expect(zip(shares, shares.dropFirst()).allSatisfy { $1 - $0 < 0.31 })
    }

    @Test("The pieces lie where the hand is, also with Reduce Motion. Without a hand they only fade then", arguments: [false, true])
    func lies(isReduced: Bool) {
        let host = Self.still(), reach = 780 * HomeView.listReach
        host.reducesMotion = { isReduced }
        host.pull(.moved(100))
        #expect(abs(host.lift - (reach - 100)) < 0.01)
        host.pull(.ended(goes: true))
        host.clock.advance(1)
        #expect(host.lift == 0 && host.motion.value == 1)
        host.model.close()
        host.clock.advance(0.06)
        #expect(host.motion.value < 1 && (host.lift > 0) == !isReduced)
    }

    @Test("A hand can stop it on its way out and pull it down again without a jump")
    func turnsAround() {
        let host = Self.still()
        host.model.open()
        host.clock.advance(1)
        host.model.close()
        host.clock.advance(0.08)
        let left = host.motion.value
        #expect(left > 0.1 && left < 0.95 && !host.isHidden)
        host.pull(.moved(1))
        #expect(abs(host.motion.value - left) < 0.01)
        host.pull(.ended(goes: false))
        host.clock.advance(1)
        #expect(host.motion.value == 0 && host.isHidden && host.blur.isHidden)
    }

    @Test("A swipe down from the clock pulls, and all else goes to the app from its beginning")
    func strip() throws {
        final class App: NSView {
            var seen: [NSEvent.EventType] = []
            override func mouseDown(with event: NSEvent) { seen.append(event.type) }
            override func mouseDragged(with event: NSEvent) { seen.append(event.type) }
            override func mouseUp(with event: NSEvent) { seen.append(event.type) }
            override func scrollWheel(with event: NSEvent) { seen.append(event.type) }
        }
        let (strip, app) = (TopStripView(frame: CGRect(x: 0, y: 0, width: 350, height: 50)), App())
        var pulls: [QuickPull] = []
        strip.below = { app }
        strip.onPull = { pulls.append($0) }
        // A click.
        strip.mouseDown(with: try Self.mouse(.leftMouseDown, 100, 700, at: 1))
        #expect(app.seen.isEmpty)
        strip.mouseUp(with: try Self.mouse(.leftMouseUp, 100, 700, at: 1.05))
        #expect(app.seen == [.leftMouseDown, .leftMouseUp] && pulls.isEmpty)
        // A drag to the side.
        app.seen = []
        strip.mouseDown(with: try Self.mouse(.leftMouseDown, 100, 700, at: 2))
        strip.mouseDragged(with: try Self.mouse(.leftMouseDragged, 130, 700, at: 2.02))
        strip.mouseUp(with: try Self.mouse(.leftMouseUp, 130, 700, at: 2.05))
        #expect(app.seen == [.leftMouseDown, .leftMouseDragged, .leftMouseUp] && pulls.isEmpty)
        // Down.
        app.seen = []
        strip.mouseDown(with: try Self.mouse(.leftMouseDown, 100, 700, at: 3))
        strip.mouseDragged(with: try Self.mouse(.leftMouseDragged, 100, 640, at: 3.2))
        strip.mouseUp(with: try Self.mouse(.leftMouseUp, 100, 640, at: 3.5))
        #expect(app.seen.isEmpty && pulls == [.moved(60), .ended(goes: true, speed: 0)])
        // Two fingers up, then down.
        pulls = []
        strip.scrollWheel(with: try Self.scroll(.began, up: 2))
        #expect(app.seen.isEmpty)
        strip.scrollWheel(with: try Self.scroll(.changed, up: 20))
        strip.scrollWheel(with: try Self.scroll(.ended, up: 0))
        #expect(app.seen.count == 3 && pulls.isEmpty)
        strip.scrollWheel(with: try Self.scroll(.began, up: -2))
        strip.scrollWheel(with: try Self.scroll(.changed, up: -70))
        strip.scrollWheel(with: try Self.scroll(.ended, up: 0))
        #expect(app.seen.count == 3 && pulls.first == .moved(72) && pulls.count == 2)
        guard case .ended(goes: true, _)? = pulls.last else { Issue.record("\(pulls)"); return }
    }

    @Test("In the window, a swipe down over an app and on Home opens Quick Settings")
    func window() throws {
        let session = MirrorWindowStatusTests.FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "", serverPath: "", mode: .defaultDesk,
            phoneShape: true, phoneSize: CGSize(width: 411, height: 891), isMain: true, session: session)
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        window.sizeDeskWindow()
        window.startSession()
        window.received(.live)
        let overlay = try #require(window.overlay), model = try #require(window.quickSettings), home = try #require(window.macHome)
        window.received(.screen(.front(ScreenPartsTests.app())))
        #expect(!overlay.topStrip.isHidden)
        window.pullQuickSettings(.moved(30))
        #expect(!model.isOpen && !overlay.quickSettings.isHidden && session.askedScreen.last == .getQuickSettings)
        window.pullQuickSettings(.ended(goes: false))
        #expect(!model.isOpen && model.share == 0)
        window.pullQuickSettings(.moved(90))
        window.pullQuickSettings(.ended(goes: true))
        #expect(model.isOpen && model.share == 1)
        model.close()
        overlay.home = .dark
        overlay.show(window.screen)
        #expect(overlay.topStrip.isHidden)
        home.beginSwipe(at: 1)
        home.moveSwipe(to: CGVector(dx: 2, dy: -80), at: 1.2)
        home.endSwipe(at: 1.5)
        #expect(model.isOpen && !home.hasOverlay)
    }

    /// A window like the Dock app's, live, with nothing on the screen.
    private static func liveWindow() -> MirrorWindowController {
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "", serverPath: "", mode: .defaultDesk,
            phoneShape: true, phoneSize: CGSize(width: 411, height: 891), isMain: true,
            session: MirrorWindowStatusTests.FakeSession(followsPhone: true, hasHome: true, hasTasks: true))
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        window.sizeDeskWindow()
        window.startSession()
        window.received(.live)
        // As after the first picture.
        window.showScreen(true)
        window.window.layoutIfNeeded()
        return window
    }

    /// macOS looks for the view under the pointer again for each scroll event. The sheet took the rest of the
    /// swipe that pulled it, so the swipe never ended: a blurred Home on which no click arrived.
    @Test("A sheet that a hand still pulls leaves the swipe and the clicks to what is under it")
    func pulledSheetTakesNothing() throws {
        let window = Self.liveWindow()
        let overlay = try #require(window.overlay), host = overlay.quickSettings
        let middle = overlay.convert(CGPoint(x: overlay.bounds.midX, y: overlay.bounds.midY), to: overlay.superview)
        #expect(overlay.hitTest(middle) == nil)
        window.pullQuickSettings(.moved(60))
        #expect(!host.isHidden && overlay.hitTest(middle) == nil)
        // AppKit sets the transforms of some layers back when it draws.
        let lift = host.lift
        window.window.contentView?.needsLayout = true
        window.window.layoutIfNeeded()
        window.window.displayIfNeeded()
        CATransaction.flush()
        #expect(lift > 100 && host.lift == lift)
        window.pullQuickSettings(.ended(goes: true))
        #expect(overlay.hitTest(middle) != nil)
        host.model.close()
        #expect(overlay.hitTest(middle) == nil)
    }

    @Test("The Home button takes a half pulled sheet away")
    func homeEndsPull() throws {
        let window = Self.liveWindow()
        let host = try #require(window.overlay?.quickSettings)
        window.pullQuickSettings(.moved(60))
        #expect(host.blur.share > 0)
        window.macHomePressed()
        #expect(host.blur.share == 0 && host.model.share == 0 && host.isHidden)
    }

    @Test("A new touch on Home ends a pull whose end never came")
    func newTouchEndsPull() throws {
        let home = try #require(Self.liveWindow().macHome)
        var pulls: [QuickPull] = []
        home.onPull = { pulls.append($0) }
        home.beginSwipe(at: 1)
        home.moveSwipe(to: CGVector(dx: 0, dy: -60), at: 1.1)
        home.beginSwipe(at: 3)
        #expect(pulls == [.moved(60), .ended(goes: false)])
    }

    @Test("Between the sizes of a phone and a desktop the pieces do not grow")
    func layout() {
        let layout = QuickSettingsLayout(CGSize(width: 507, height: 723), topInset: 34)
        #expect(layout.cell == 70 && layout.side < 507 * 0.7)
    }

    @Test("The bar takes clicks on itself and leaves the app's buttons above it alone")
    func bar() {
        let bar = HomeBarView(frame: CGRect(x: 0, y: 0, width: 411, height: 32))
        #expect(bar.hitTest(CGPoint(x: 205, y: 10)) === bar && bar.hitTest(CGPoint(x: 205, y: 28)) == nil && bar.hitTest(CGPoint(x: 40, y: 10)) == nil)
        bar.isOnHome = true
        #expect(bar.hitTest(CGPoint(x: 40, y: 28)) === bar)
    }

    @Test("A long title in the menu bar is cut")
    func title() {
        #expect(SongItem.short("Stronger") == "Stronger")
        #expect(SongItem.short("All The Stars (From \"Black Panther\")").count <= 24)
    }
}
