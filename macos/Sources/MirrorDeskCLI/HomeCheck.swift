import CoreImage
import CoreVideo
import Foundation
import MirrorDesk
import MirrorRenderer

/// Mirror Home over the new link, on a real phone that stays locked: opens it on a new display as
/// a desk window does, finds Calculator with the search, touches it, and comes back with Home and
/// with Back. Needs the cable. Takes about 25 s. Opens no window.
///
/// The pictures in `folder` show the apps of the phone's owner. Do not share them.
struct HomeCheck {
    static let home = "dev.mirror.companion/.home.HomeActivity"
    /// The desk window's size, 1067 x 667 dp.
    private static let size = (width: 1600, height: 1000, dpi: MirrorMode.deskDpi)

    let adb: AdbClient
    let server: ScrcpyServer
    let folder: URL?

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server) {
            try await OwnTasks(adb: adb, serial: $0).requireClosed(Calculator.package)
        }
        let tasks = await OwnTasks(adb: adb, serial: temporary.phone.serial)
        let desks = (0..<2).map { _ in
            HomeDesk(session: LinkWindowSession(link: temporary.link), adb: adb, serial: temporary.phone.serial, folder: folder)
        }
        do {
            try await run(desks[0], temporary.phone, tasks)
            try await move(from: desks[0], to: desks[1], temporary.phone)
        } catch {
            try? desks[0].save("failed")
            await tasks.endAll()
            desks.forEach { $0.session.stop() }
            try? await temporary.remove()
            throw error
        }
        await tasks.endAll()
        desks.forEach { $0.session.stop() }
        try await Task.sleep(for: .seconds(1))
        try await temporary.remove()
        print("PASS: Mirror Home opens over the link, opens an app on its own display, and comes back")
    }

    private func run(_ desk: HomeDesk, _ phone: PhoneEndpoint, _ tasks: OwnTasks) async throws {
        let start = ContinuousClock.now
        try await desk.session.start(config(for: phone), on: phone, app: nil)
        let live = ContinuousClock.now
        desk.session.openHome()
        try await desk.expect(Self.home, "after OpenHome")
        print("ok: live after \(ms(live - start)) ms, Mirror Home in front \(ms(.now - live)) ms later (each look takes about 100 ms)")
        try await Task.sleep(for: .seconds(1))
        try desk.save("home")
        try await pullList(desk)

        try await openCalculator(desk, tasks)
        try desk.save("calculator")
        desk.session.openHome()
        try await desk.expect(Self.home, "after Home")
        try await Task.sleep(for: .seconds(1))
        try desk.save("home-again")
        print("ok: Home brings Mirror Home back")

        try await openCalculator(desk, tasks)
        try await desk.expect(Calculator.package + "/", "before Back")
        desk.press(.back)
        try await desk.expect(Self.home, "after Back in the app")
        desk.press(.back)
        try await Task.sleep(for: .seconds(1))
        try await desk.expect(Self.home, "after Back in Mirror Home")
        print("ok: Back leaves the app, and does not leave Mirror Home")
    }

    /// A finger pulls the app list up, and another one down again.
    private func pullList(_ desk: HomeDesk) async throws {
        guard let home = desk.sample else { throw CheckFailure("no picture of Mirror Home") }
        try await desk.expect(Self.home, "before a swipe")
        try await desk.swipe(x: Self.size.width / 2, from: Self.size.height - 40, to: Self.size.height / 3)
        try await Task.sleep(for: .seconds(1))
        try desk.save("apps")
        // On a black wallpaper only the icons and their names change, a quarter of the picture.
        guard let list = desk.sample, case let part = list.change(from: home), part > 0.15 else { throw CheckFailure("a swipe up did not open the app list") }
        print("note: \(Int(part * 100))% of the picture changed")
        try await desk.expect(Self.home, "before the swipe down")
        try await desk.swipe(x: Self.size.width / 2, from: Self.size.height / 3, to: Self.size.height - 40)
        try await Task.sleep(for: .seconds(1))
        guard let again = desk.sample, again.change(from: home) < 0.05 else { throw CheckFailure("a swipe down did not close the app list") }
        print("ok: a swipe up opens the app list, and a swipe down closes it")
    }

    /// The phone keeps the display of a Mac that went away for 70 s. A new window opens Mirror Home
    /// in that time, and must keep it when the old display closes.
    private func move(from old: HomeDesk, to new: HomeDesk, _ phone: PhoneEndpoint) async throws {
        try await new.session.start(config(for: phone), on: phone, app: nil)
        new.session.openHome()
        try await new.expect(Self.home, "on a second display")
        old.session.stop()
        try await Task.sleep(for: .seconds(3))
        try await new.expect(Self.home, "after the first display closed")
        print("ok: a second window opens Mirror Home, and keeps it when the first display closes")
    }

    private func config(for phone: PhoneEndpoint) -> NativeMirrorConfig {
        NativeMirrorConfig(mode: .desk(width: Self.size.width, height: Self.size.height, dpi: Self.size.dpi),
                           serverPath: server.path, transport: phone.transport)
    }

    private func openCalculator(_ desk: HomeDesk, _ tasks: OwnTasks) async throws {
        try await desk.expect(Self.home, "before typing")
        desk.session.sendControl(ScrcpyControlEncoder.injectText("calculator"))
        try await Task.sleep(for: .seconds(1))
        try desk.save("search")
        try await desk.expect(Self.home, "before a touch")
        // The first result: the first icon of the grid, under the search field.
        desk.touch(x: 88 * Self.size.dpi / 160, y: 130 * Self.size.dpi / 160)
        if let display = desk.shownDisplay { try await tasks.note(Calculator.package, on: display) }
        try await desk.expect(Calculator.package + "/", "after a touch on its icon")
        try await Task.sleep(for: .seconds(1))
        print("ok: typed a search, touched the icon, Calculator is in front on the same display")
    }

    private func ms(_ time: Duration) -> Int { Int(time / .milliseconds(1)) }
}

/// One desk session, with hands and eyes on it.
final class HomeDesk: @unchecked Sendable {
    let session: LinkWindowSession
    private let adb: AdbClient
    private let serial: String
    private let folder: URL?
    private let lock = NSLock()
    private var picture: CVPixelBuffer?
    private var display: Int?
    private var problem: String?

    init(session: LinkWindowSession, adb: AdbClient, serial: String, folder: URL?) {
        (self.session, self.adb, self.serial, self.folder) = (session, adb, serial, folder)
        session.onPicture = { [weak self] picture in self?.lock.withLock { self?.picture = picture } }
        session.onEvent = { [weak self] event in
            switch event {
            case .display(let id): self?.lock.withLock { self?.display = id }
            case .noHome(let reason), .ended(let reason): self?.lock.withLock { self?.problem = reason }
            case .note(let text): print("note: \(text)")
            default: break
            }
        }
    }

    /// Waits up to 5 s until the activity in front on the session's display starts with `wanted`.
    func expect(_ wanted: String, _ moment: String) async throws {
        var seen = "nothing"
        for _ in 0..<50 {
            if let problem = lock.withLock({ problem }) { throw CheckFailure("\(moment): \(problem)") }
            if let id = lock.withLock({ display }) {
                let dump = try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell", "dumpsys", "activity", "activities"])
                seen = PhoneApps.front(onDisplay: id, in: dump.stdout) ?? "nothing"
                if seen.hasPrefix(wanted) { return }
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw CheckFailure("\(moment): \(seen) is in front, expected \(wanted)")
    }

    var shownDisplay: Int? { lock.withLock { display } }

    var sample: PictureSample? { lock.withLock { picture }.flatMap { PictureSample($0) } }

    func touch(x: Int, y: Int) {
        for action in [ScrcpyControlEncoder.TouchAction.down, .up] { touch(action, x: x, y: y) }
    }

    private func touch(_ action: ScrcpyControlEncoder.TouchAction, x: Int, y: Int) {
        guard let picture = lock.withLock({ picture }), let width = UInt16(exactly: CVPixelBufferGetWidth(picture)),
              let height = UInt16(exactly: CVPixelBufferGetHeight(picture)) else { return }
        session.sendControl(ScrcpyControlEncoder.injectTouch(
            action: action, pointerId: 0, x: Int32(clamping: x), y: Int32(clamping: y), screenWidth: width, screenHeight: height,
            pressure: action == .up ? 0 : 1, actionButton: 0, buttons: 0))
    }

    /// Takes 0.3 s.
    func swipe(x: Int, from start: Int, to end: Int) async throws {
        touch(.down, x: x, y: start)
        for step in 1...20 {
            try await Task.sleep(for: .milliseconds(15))
            touch(.move, x: x, y: start + (end - start) * step / 20)
        }
        touch(.up, x: x, y: end)
    }

    func press(_ key: ScrcpyControlEncoder.AndroidKeyCode) {
        ScrcpyControlEncoder.tapKeycode(key.rawValue).forEach { session.sendControl($0) }
    }

    /// Saves the last picture as a PNG, when there is a folder for it.
    func save(_ name: String) throws {
        guard let folder else { return }
        guard let picture = lock.withLock({ picture }) else { throw CheckFailure("no picture from the phone for \(name)") }
        try CIContext().writePNGRepresentation(
            of: CIImage(cvPixelBuffer: picture), to: folder.appendingPathComponent("\(name).png"), format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB())
    }
}
