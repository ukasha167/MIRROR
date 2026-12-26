import AppKit
import CoreVideo
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The rules behind the parts that the Mac draws over the phone's picture.
@MainActor
@Suite("Bars and gestures over the picture", .timeLimit(.minutes(1)))
struct ScreenPartsTests {
    static func app(_ task: UInt32 = 11, hidesTop: Bool = false, hidesBottom: Bool = false) -> FrontApp {
        FrontApp(task: task, app: "com.example.app\(task)", label: "App \(task)", hidesTopBar: hidesTop, hidesBottomBar: hidesBottom)
    }
    static let home = FrontApp(task: 0, app: "", label: "", hidesTopBar: false, hidesBottomBar: false)
    static let bars = LinkSession.ScreenNews.bars(BarsReserved(outcome: .done, detail: ""))

    @Test("The status bar ends under the camera, in the pixels of the display")
    func space() {
        let pixel = PhoneBars(hole: PhoneLook.Hole(x: 187, y: 0, width: 41.5, height: 41.1))
        // An iPhone's bar is higher than this camera needs.
        #expect(pixel == PhoneBars() && pixel.request(dpi: 420) == ReserveBars(top: 142, bottom: 84))
        #expect(PhoneBars(hole: PhoneLook.Hole(x: 0, y: 0, width: 10, height: 66)).top == 66)
        // A crafted hole cannot take the whole screen.
        #expect(PhoneBars(hole: PhoneLook.Hole(x: 0, y: 0, width: 10, height: 900)).top == 80)
    }

    @Test("Bars show when the apps leave space, and go while a film hides them")
    func shows() {
        var state = ScreenState()
        #expect(!state.showsStatusBar && !state.takesBackSwipes)
        _ = state.received(Self.bars)
        _ = state.received(.front(Self.app()))
        #expect(state.showsStatusBar && state.showsHomeBar && state.takesBackSwipes)
        _ = state.received(.front(Self.app(hidesTop: true, hidesBottom: true)))
        #expect(!state.showsStatusBar && !state.showsHomeBar && state.takesBackSwipes)
        _ = state.received(.front(Self.home))
        #expect(state.showsStatusBar && state.showsHomeBar && !state.takesBackSwipes)
        _ = state.received(.bars(BarsReserved(outcome: .notSupported, detail: "")))
        #expect(!state.showsStatusBar)
    }

    @Test("A shade comes under the clock only where the app draws light and dark there, and never on Home")
    func shade() throws {
        // Light above and dark below, then the other way round: one colour at the top each time.
        #expect(try #require(PictureSample(try MirrorFrameSinkTests.picture())).glance(after: nil).topIsMixed == false)
        let mixed = try #require(PictureSample(try Self.striped()))
        #expect(mixed.glance(after: nil).topIsMixed)
        let overlay = ScreenOverlay(frame: CGRect(x: 0, y: 0, width: 300, height: 650))
        var state = ScreenState()
        _ = state.received(Self.bars)
        _ = state.received(.front(Self.app()))
        _ = state.seen(PictureGlance(topIsMixed: true))
        overlay.show(state)
        #expect(overlay.shade.alphaValue == 1)
        _ = state.received(.front(Self.app(hidesTop: true)))
        overlay.show(state)
        #expect(overlay.shade.alphaValue == 0)
        _ = state.received(.front(Self.app()))
        overlay.home = .dark
        overlay.show(state)
        #expect(overlay.shade.alphaValue == 0)
    }

    /// The left half is white, the right half black.
    private static func striped() throws -> CVPixelBuffer {
        let buffer = try MirrorFrameSinkTests.empty()
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0)), bytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        for row in 0..<CVPixelBufferGetHeightOfPlane(buffer, 0) { memset(base + row * bytes, 235, 32) }
        return buffer
    }

    @Test("A black picture is asked about once, and only the phone's yes brings the card")
    func hidden() {
        var state = ScreenState()
        _ = state.received(.front(Self.app()))
        #expect(state.seen(PictureGlance(isBlack: true)) == .checkHidden && !state.isHidden)
        #expect(state.seen(PictureGlance(isBlack: true)) == nil)
        _ = state.received(.hidden(HiddenResult(task: 11, hidden: false)))
        #expect(!state.isHidden)
        // Another app over the black one is black too.
        #expect(state.received(.front(Self.app(12))) == .checkHidden)
        _ = state.received(.hidden(HiddenResult(task: 11, hidden: true)))
        #expect(!state.isHidden)
        _ = state.received(.hidden(HiddenResult(task: 12, hidden: true)))
        #expect(state.isHidden)
        #expect(state.seen(PictureGlance(topIsLight: true)) == nil && !state.isHidden)
        // The answer comes late, and the app shows something again.
        _ = state.received(.hidden(HiddenResult(task: 12, hidden: true)))
        #expect(!state.isHidden)
    }

    @Test("A swipe back is flat, goes inwards and far enough, and can be taken back")
    func edge() throws {
        #expect(EdgeSwipe(x: 100, width: 400) == nil)
        var left = try #require(EdgeSwipe(x: 10, width: 400))
        #expect(left.move(CGVector(dx: 4, dy: 0)) == .wait && left.move(CGVector(dx: 6, dy: 1)) == .back(10) && !left.goesBack)
        #expect(left.move(CGVector(dx: 50, dy: 40)) == .back(60) && left.goesBack)
        #expect(left.move(CGVector(dx: -20, dy: 0)) == .back(40) && left.goesBack)
        #expect(left.move(CGVector(dx: -15, dy: 0)) == .back(25) && !left.goesBack)
        #expect(left.move(CGVector(dx: 20, dy: 0)) == .back(45) && !left.goesBack)
        #expect(left.move(CGVector(dx: 15, dy: 0)) == .back(60) && left.goesBack)
        #expect(left.move(CGVector(dx: -50, dy: 0)) == .back(10) && !left.goesBack)
        var right = try #require(EdgeSwipe(x: 390, width: 400))
        #expect(right.move(CGVector(dx: -60, dy: 0)) == .back(60) && right.goesBack)
        var list = try #require(EdgeSwipe(x: 10, width: 400))
        #expect(list.move(CGVector(dx: 5, dy: 9)) == .pass)
        var outwards = try #require(EdgeSwipe(x: 10, width: 400))
        #expect(outwards.move(CGVector(dx: -9, dy: 0)) == .pass)
    }

    @Test("The bar: a click and a quick hand go Home, a slow one opens the App Switcher, a short way goes back")
    func homeDrag() {
        func drag(_ steps: [(Double, CGFloat)], end: Double) -> HomeDrag.End {
            var drag = HomeDrag()
            for (time, up) in steps { drag.move(to: CGVector(dx: 0, dy: up), at: time) }
            return drag.end(at: end)
        }
        #expect(drag([], end: 0.1) == .home && drag([(0.05, 2)], end: 0.1) == .home)
        #expect(drag([(0.1, 15), (0.5, 25), (0.6, 25)], end: 0.65) == .nothing)
        #expect(drag([(0.1, 60), (0.5, 120), (0.6, 121)], end: 0.65) == .recents)
        // Quick and short.
        #expect(drag([(0.02, 8), (0.04, 18), (0.06, 30)], end: 0.07) == .home)
        // Thrown back down.
        #expect(drag([(0.1, 60), (0.4, 200), (0.42, 160), (0.44, 100)], end: 0.45) == .nothing)
        var rests = HomeDrag()
        rests.move(to: CGVector(dx: 0, dy: 150), at: 0.2)
        rests.move(to: CGVector(dx: 1, dy: 151), at: 0.3)
        let early = rests.rests(at: 0.3), then = rests.rests(at: 0.37), again = rests.rests(at: 0.4)
        #expect(!early && then && !again)
        #expect(rests.end(at: 0.5) == .recents)
        // From there a quick hand still goes Home.
        for step in 1...4 { rests.move(to: CGVector(dx: 0, dy: 150 + 15 * CGFloat(step)), at: 0.5 + 0.016 * Double(step)) }
        #expect(rests.end(at: 0.565) == .home)
        var low = HomeDrag()
        low.move(to: CGVector(dx: 0, dy: 20), at: 0.1)
        let isUp = low.rests(at: 1)
        #expect(!isUp)
    }

    @Test("The app under the hand gets smaller, stays under it, and is where the App Switcher shows it a quarter up")
    func place() {
        let size = CGSize(width: 400, height: 800), whole = CGRect(origin: .zero, size: size)
        #expect(HomeDrag.place(CGVector(dx: 0, dy: 0), in: size) == whole && HomeDrag.place(CGVector(dx: 0, dy: -50), in: size) == whole)
        var last = whole
        for up in stride(from: CGFloat(1), through: 800, by: 1) {
            let rect = HomeDrag.place(CGVector(dx: 0, dy: up), in: size)
            #expect(rect.width < last.width && last.width - rect.width < 1.1 && abs(rect.midX - 200) < 0.001 && rect.minY > last.minY)
            last = rect
        }
        let quarter = HomeDrag.place(CGVector(dx: 0, dy: 200), in: size), card = SwitcherLayout(bounds: size).rect(0)
        #expect(abs(quarter.width - card.width) < 4 && abs(quarter.minY - card.minY) < 4)
        #expect(HomeDrag.place(CGVector(dx: 30, dy: 200), in: size).midX == 230)
    }

    @Test("The message about an app in use goes when the app is back or another one opens here")
    func away() {
        let music = AppOnPhone(task: 11, app: "com.example.app11", label: "Music", icon: Data())
        func gone(_ next: FrontApp) -> ScreenState {
            var state = ScreenState()
            _ = state.received(.front(Self.app()))
            _ = state.received(.appOnPhone(music))
            _ = state.received(.front(next))
            return state
        }
        // What was under it as it went.
        var state = gone(Self.app(12))
        #expect(state.away == music && gone(Self.home).away == music)
        _ = state.received(.front(Self.app(13)))
        #expect(state.away == nil)
        state = gone(Self.home)
        _ = state.received(.front(Self.app()))
        #expect(state.away == nil)
        state = gone(Self.home)
        _ = state.received(.appOnPhone(AppOnPhone(task: 0, app: "", label: "", icon: Data())))
        #expect(state.away == nil)
    }

    @Test("The arrow comes out, snaps to a circle, stretches with the finger, and is gone after the end")
    func arrow() {
        func rest(_ motion: inout BackArrowMotion) { for _ in 0..<240 { motion.step(1.0 / 60) } }
        var motion = BackArrowMotion()
        motion.follow(distance: 8, up: 0, goesBack: false, display: 411)
        rest(&motion)
        #expect(motion.phase == .entering && motion.x.value == 4 && motion.width.value > 10 && motion.width.value <= 66)
        motion.follow(distance: 20, up: 0, goesBack: true, display: 411)
        rest(&motion)
        #expect(motion.phase == .armed && motion.width.value == 48 && motion.height.value == 48 && motion.farCorner.value == 24 && motion.x.value == 14)
        motion.follow(distance: 411, up: 300, goesBack: true, display: 411)
        rest(&motion)
        #expect(motion.width.value > 58 && motion.x.value > 17 && motion.y.value > 0 && motion.y.value < 110)
        motion.follow(distance: 300, up: 0, goesBack: false, display: 411)
        #expect(motion.phase == .disarmed)
        motion.follow(distance: 340, up: 0, goesBack: true, display: 411)
        rest(&motion)
        motion.end(goesBack: true)
        motion.step(1.0 / 60)
        // It squeezes.
        #expect(motion.scale.value < 1 && motion.phase == .committed)
        rest(&motion)
        #expect(motion.phase == .gone && !motion.step(1.0 / 60))
        motion.follow(distance: 5, up: 0, goesBack: false, display: 411)
        motion.end(goesBack: false)
        rest(&motion)
        #expect(motion.phase == .gone)
    }

    @Test("A spring ends at its place, and the size of its steps changes nothing", arguments: [0.3, 0.8, 1])
    func spring(damping: CGFloat) {
        func run(_ steps: Int) -> SpringValue {
            var value = SpringValue(0)
            value.spring = .init(850, damping)
            value.rest(at: 10)
            for _ in 0..<steps { value.step(0.1 / CGFloat(steps)) }
            return value
        }
        #expect(abs(run(2).value - run(24).value) < 0.001)
        var value = run(1)
        for _ in 0..<600 { value.step(1.0 / 60) }
        #expect(value.value == 10 && value.isStill)
    }

    @Test("The clock has the phone's time zone and format, and the bar the phone's size of text")
    func statusBar() {
        let date = Date(timeIntervalSince1970: 1_800_000_000) // 08:00 UTC
        func status(_ clock24: Bool, _ zone: String) -> PhoneStatus {
            PhoneStatus(battery: 80, charging: false, wifi: 3, mobile: 255, clock24: clock24, timeZone: zone)
        }
        #expect(StatusBarView.time(date, status(true, "Asia/Karachi")) == "13:00")
        #expect(StatusBarView.time(date, status(false, "Asia/Karachi")) == "1:00")
        #expect(StatusBarView.time(date, status(true, "No/Where")) == StatusBarView.time(date, nil))
        for name in ["wifi", "cellularbars", "eye.slash", InUseTexts.symbol] {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil)
        }
        let view = StatusBarView(frame: CGRect(x: 0, y: 0, width: 340, height: 34))
        view.now = { date }
        view.status = status(true, "Asia/Karachi")
        #expect(view.timeShown == "13:00" && view.accessibilityLabel() == "Phone: 13:00, battery 80 percent" && !view.isRunning)
        func battery() -> BatteryView? { view.subviews.compactMap { $0 as? BatteryView }.first }
        #expect(battery()?.look == BatteryView.Look(charge: 80))
        view.style = PhoneStyle(textScale: 115, batteryPercent: true, backArrow: 0, backDisc: 0)
        #expect(battery()?.look == BatteryView.Look(charge: 80, showsNumber: true, scale: 1.15))
        // 0: the phone does not know it. A crafted size stays readable.
        view.style = PhoneStyle(textScale: 60000, batteryPercent: false, backArrow: 0, backDisc: 0)
        #expect(battery()?.look.scale == 2)
        view.status = PhoneStatus(battery: 255, charging: false, wifi: 3, mobile: 255, clock24: true, timeZone: "")
        #expect(battery()?.isHidden == true)
        view.run(true)
        #expect(view.isRunning)
        view.run(false)
        #expect(!view.isRunning)
    }

    @Test("The watch reports a change once, looks at the last picture too, and leaves the rest alone")
    func watch() async throws {
        let seen = LinkBox<[PictureGlance]>([])
        let watch = PictureWatch { glance in seen.edit { $0.append(glance) } }
        let (bright, black) = (try MirrorFrameSinkTests.picture(), try MirrorFrameSinkTests.empty())
        watch.came(bright)
        #expect(seen.value.map(\.isBlack) == [false])
        // Within the pause: one look at the last of them.
        for picture in [bright, bright, black] { watch.came(picture) }
        #expect(seen.value.count == 1)
        #expect(await linkEventually { seen.value.map(\.isBlack) == [false, true] })
        watch.came(black)
        try await Task.sleep(for: .seconds(2 * PictureWatch.pause))
        #expect(seen.value.count == 2)
        watch.reset()
        watch.came(black)
        #expect(await linkEventually { seen.value.count == 3 })
    }
}
