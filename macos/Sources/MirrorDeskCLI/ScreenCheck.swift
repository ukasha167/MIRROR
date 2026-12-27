import CoreImage
import CoreVideo
import Foundation
import MirrorDesk
import MirrorLink
import MirrorRenderer

/// What the Dock app's window learns about the phone's screen, on a real phone that stays locked: the app in
/// front, the status, space for the bars at two sizes, Back without a key, a hidden screen, and an app that opens
/// on the phone. The window stays off the screen. Uses its own Settings, Clock and Calculator, and a private tab
/// of Chrome if that is closed. Needs the cable. Takes about 30 s.
///
/// The pictures in `folder` show the phone. Do not share them.
@MainActor
struct ScreenCheck {
    private static let settings = "com.android.settings/.Settings"
    private static let calculator = "com.google.android.calculator/com.android.calculator2.Calculator"
    private static let clock = "com.google.android.deskclock/com.android.deskclock.DeskClock"
    private static let chrome = "com.android.chrome"
    private static let privateTab = "org.chromium.chrome.browser.incognito.OPEN_PRIVATE_TAB"

    let adb: AdbClient
    let server: ScrcpyServer
    let folder: URL?
    /// `quick-check`: Quick Settings and the space on Home. Opens no app, so it runs whatever is open on the phone.
    var isQuick = false

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server) { @MainActor [adb] serial in
            let tasks = OwnTasks(adb: adb, serial: serial)
            for app in isQuick ? [] : ["com.android.settings", "com.google.android.calculator", "com.google.android.deskclock"] {
                try await tasks.requireClosed(app)
            }
        }
        let tasks = OwnTasks(adb: adb, serial: temporary.phone.serial)
        let window = MirrorWindowController(
            phone: temporary.phone, adbPath: adb.adbPath, serverPath: server.path, mode: .defaultDesk, phoneShape: true,
            phoneSize: await temporary.screen(), isMain: true, session: LinkWindowSession(link: temporary.link))
        window.onStatus = { print("note: \($0)") }
        do {
            window.phoneLearned(try await temporary.service.look(serial: temporary.phone.serial), dpi: await temporary.dpi())
            try await run(window, tasks)
        } catch {
            // First: the end of the window moves them to the phone's own screen.
            await tasks.endAll()
            window.close()
            try? await Task.sleep(for: .seconds(1))
            try? await temporary.remove()
            throw error
        }
        await tasks.endAll()
        let isLeft = try await !tasks.left().isEmpty
        try await temporary.remove()
        if isLeft { throw CheckFailure("an app that this check started still runs") }
        try await Task.sleep(for: .seconds(1))
        let left = try await PhoneTraces(adb: adb, serial: temporary.phone.serial).leftovers()
        guard left.isEmpty else { throw CheckFailure("left behind: \(left.joined(separator: ", "))") }
        if isQuick { return print("PASS: Quick Settings works on the phone, and nothing is left behind") }
        print("PASS: the window knows what the phone shows, the apps keep space for its bars, and nothing is left behind")
    }

    private func run(_ window: MirrorWindowController, _ tasks: OwnTasks) async throws {
        window.startHidden()
        try await wait("the window is live") { window.isLive && window.shownDisplay != nil }
        guard let display = window.shownDisplay else { throw CheckFailure("the phone named no display") }
        try await wait("Mirror Home in front") { window.frontApp?.task == 0 }
        try await wait("the phone's status") { window.phoneStatus != nil }
        if let status = window.phoneStatus {
            print("ok: battery \(status.battery), charging \(status.charging), Wi-Fi \(status.wifi), mobile \(status.mobile), "
                + "24 hours \(status.clock24), time zone \(status.timeZone.isEmpty ? "missing" : "known")")
        }
        try await wait("the phone's text size and colours") { window.phoneStyle != nil }
        guard let style = window.phoneStyle, style.textScale > 0, style.backArrow != 0, style.backDisc != 0 else {
            throw CheckFailure("the phone does not know its text size or its colours")
        }
        guard let density = window.wantedDisplay?.dpi, try await shell("wm", "density").contains("\(density)") else {
            throw CheckFailure("the display has not the phone's density")
        }
        print("ok: text \(style.textScale)%, number in the battery \(style.batteryPercent), density \(density) as on the phone")
        try await wait("space for the bars") { window.hasBars }
        try await spaces(window, display, "home")
        try await quickSettings(window)
        if isQuick { return window.close() }

        let clock = try await open(Self.clock, window, tasks, display)
        guard window.appToReopen == "com.google.android.deskclock" else { throw CheckFailure("the window would reopen \(window.appToReopen ?? "Home")") }
        try await spaces(window, display, "clock")
        window.drag(toDp: 700)
        try await wait("the tablet's size") { window.wantedDisplay.map { Int($0.width) == Int(window.pictureSize.width) } ?? false }
        try await Task.sleep(for: .milliseconds(800))
        try await spaces(window, display, "clock-tablet")
        window.pressPhoneSize()
        try await wait("the phone's size") { window.wantedDisplay.map { Int($0.width) == Int(window.pictureSize.width) } ?? false }

        let calculator = try await open(Self.calculator, window, tasks, display)
        guard try await shell("dumpsys", "window").contains("isKeyguardShowing=true") else { throw CheckFailure("someone unlocked the phone") }
        window.pressOpenOnPhone()
        for _ in 0..<60 where try await tasks.display(of: calculator) != 0 { try await Task.sleep(for: .milliseconds(50)) }
        guard try await tasks.display(of: calculator) == 0, try await tasks.isFirst(calculator, on: 0) else {
            throw CheckFailure("Calculator did not come to the front of the phone")
        }
        try await wait("Mirror Home after the app left") { window.frontApp?.task == 0 }
        let onPhone = try await sources(on: 0)
        window.pressRecents()
        try await wait("the phone's app in the switcher") { window.seenCards?.contains { $0.task == calculator } ?? false }
        window.chooseCard(task: calculator)
        try await wait("the app back from the phone") { window.frontApp.map { Int($0.task) == calculator } ?? false }
        print("ok: the switcher has the phone's app and brings it back")
        // Android put its own launcher under it.
        window.pressOpenOnPhone()
        try await isOnPhone(calculator, window, tasks, "after it came back")
        // As a tap on the phone's media player: an app from the background opens here, and leaves at the first news,
        // while Android still animates it. Not Calculator: it shows over the lock screen, which repairs its picture.
        async let opened = shell("am", "start", "--display", "\(display)", "-n", Self.clock)
        try await wait("Clock from the background") { window.frontApp.map { Int($0.task) == clock } ?? false }
        window.pressOpenOnPhone()
        _ = try await opened
        try await isOnPhone(clock, window, tasks, "while it opens")
        guard onPhone.isEmpty else { throw CheckFailure("the phone's own screen has space for the Mac's bars") }
        print("ok: an app opened on the phone and gave its space back")

        try await back(window, tasks, display)
        try await hidden(window, tasks, display)
        window.close()
        try await Task.sleep(for: .seconds(1))
        guard try await sources(on: 0).isEmpty else { throw CheckFailure("an app kept space for the Mac's bars after the session") }
        print("ok: after the session no app has space for the Mac's bars")
    }

    /// Waits until the app is on the phone, and ends it there. Its picture has to be there too: otherwise the
    /// phone shows it black.
    private func isOnPhone(_ task: Int, _ window: MirrorWindowController, _ tasks: OwnTasks, _ moment: String) async throws {
        for _ in 0..<60 where try await tasks.display(of: task) != 0 { try await Task.sleep(for: .milliseconds(50)) }
        try await wait("Mirror Home after the app left \(moment)") { window.frontApp?.task == 0 }
        try await Task.sleep(for: .seconds(1))
        let picture = Self.display(ofPicture: task, in: try await shell("dumpsys", "SurfaceFlinger"))
        try await tasks.end(task)
        guard picture == 0 else { throw CheckFailure("\(moment): the app is on the phone, its picture on display \(picture ?? -1)") }
        guard try await front(window.shownDisplay ?? -1) == HomeCheck.home else { throw CheckFailure("\(moment): Mirror Home is not in front") }
        print("ok: an app went to the phone \(moment), with its picture")
    }

    /// From Android's tree of what it draws, where each display has a line and its tasks lines below that:
    /// ` ├─ Display 0 name="..."#12` and ` │  │  ├─ Task=8708#216483 alpha=1`.
    static func display(ofPicture task: Int, in dump: String) -> Int? {
        var display: Int?
        for line in dump.split(separator: "\n") {
            if let found = line.firstMatch(of: /[├└]─ Display (\d+) name=/) { display = Int(found.1) }
            if line.contains("─ Task=\(task)#") { return display }
        }
        return nil
    }

    private func open(_ component: String, _ window: MirrorWindowController, _ tasks: OwnTasks, _ display: Int) async throws -> Int {
        let package = String(component.prefix { $0 != "/" })
        let task = try await tasks.start(component, on: display)
        try await wait("news about \(package)") { window.frontApp.map { Int($0.task) == task && $0.app == package && !$0.label.isEmpty } ?? false }
        print("ok: the window knows that \(window.frontApp?.label ?? "") is in front")
        return task
    }

    /// Back without a key: from a second screen of Settings to the first.
    private func back(_ window: MirrorWindowController, _ tasks: OwnTasks, _ display: Int) async throws {
        let second = "com.android.settings/.Settings$NetworkDashboardActivity"
        _ = try await open(Self.settings, window, tasks, display)
        _ = try await shell("am", "start", "--display", "\(display)", "-n", second.replacing("$", with: "\\$"))
        try await tasks.expect(second, on: display, "before Back")
        try await Task.sleep(for: .seconds(1))
        window.goBack()
        for _ in 0..<40 where try await front(display)?.hasPrefix(second) != false { try await Task.sleep(for: .milliseconds(50)) }
        guard try await front(display) == "com.android.settings/.Settings" else { throw CheckFailure("Back did not return to the first screen of Settings") }
        print("ok: Back without a key")
    }

    private func hidden(_ window: MirrorWindowController, _ tasks: OwnTasks, _ display: Int) async throws {
        do { try await tasks.requireClosed(Self.chrome) } catch { return print("note: Chrome is open on the phone, so no hidden screen was tried") }
        let found = try await shell("cmd", "package", "query-activities", "--brief", "-a", Self.privateTab)
        guard let component = found.split(whereSeparator: \.isWhitespace).map(String.init).first(where: { $0.hasPrefix(Self.chrome + "/") }) else {
            return print("note: Chrome has no private tabs, so no hidden screen was tried")
        }
        _ = try await tasks.start(component, on: display, action: Self.privateTab)
        try await wait("the card on a private tab") { window.isScreenHidden }
        try save(window, "hidden")
        window.pressBack()
        try await wait("the end of the card") { !window.isScreenHidden }
        print("ok: a hidden screen was found, and Back left it")
    }

    // MARK: - Space

    /// The space that Android notes for the tasks of a display, as "statusBars 75" and "navigationBars 36".
    private func sources(on display: Int) async throws -> [String] {
        let dump = try await shell("dumpsys", "window", "displays")
        guard let block = ("\n" + dump).components(separatedBy: "\n  Display: ").first(where: { $0.hasPrefix("mDisplayId=\(display)") }) else {
            throw CheckFailure("Android does not list display \(display)")
        }
        return block.matches(of: /type=(statusBars|navigationBars) attachedInsets=Insets\{left=0, top=(\d+), right=0, bottom=(\d+)\}/)
            .map { "\($0.1) \($0.1 == "statusBars" ? $0.2 : $0.3)" }
    }

    private func spaces(_ window: MirrorWindowController, _ display: Int, _ name: String) async throws {
        try await Task.sleep(for: .milliseconds(700))
        try save(window, name)
        guard let space = window.space else { throw CheckFailure("\(name): the window wants no space") }
        let found = try await Set(sources(on: display))
        // No space is no line at all.
        let wanted = space.bottom == 0 ? ["statusBars \(space.top)"] : ["statusBars \(space.top)", "navigationBars \(space.bottom)"]
        guard found == Set(wanted) else {
            throw CheckFailure("\(name): the apps have \(found.sorted()), expected \(space.top) and \(space.bottom) pixels")
        }
        print("ok: \(name): every app keeps \(space.top) and \(space.bottom) pixels")
    }

    private func front(_ display: Int) async throws -> String? {
        PhoneApps.front(onDisplay: display, in: try await shell("dumpsys", "activity", "activities"))
    }

    // MARK: - Tools

    func shell(_ arguments: String...) async throws -> String {
        try await ProcessCommandRunner().run(adb.adbPath, ["-d", "shell"] + arguments).stdout
    }

    func wait(_ what: String, _ condition: () -> Bool) async throws {
        for _ in 0..<1000 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        if !condition() { throw CheckFailure("waited 5 s for \(what)") }
    }

    private func save(_ window: MirrorWindowController, _ name: String) throws {
        guard let folder, let picture = window.picture else { return }
        try CIContext().writePNGRepresentation(
            of: CIImage(cvPixelBuffer: picture), to: folder.appendingPathComponent("\(name).png"), format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB())
    }
}
