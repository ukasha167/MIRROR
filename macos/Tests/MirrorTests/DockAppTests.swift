import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The Dock app's window, controller and menu. No window goes on screen.
@MainActor
@Suite("Dock app", .timeLimit(.minutes(1)))
struct DockAppTests {
    private typealias FakeSession = MirrorWindowStatusTests.FakeSession

    private func window(_ session: FakeSession = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)) -> MirrorWindowController {
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "", serverPath: "", mode: .defaultDesk,
            phoneShape: true, phoneSize: CGSize(width: 457, height: 990), isMain: true, session: session)
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        window.sizeDeskWindow()
        return window
    }

    private func picture() throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &made)
        return try #require(made)
    }

    private func dock() -> DockController {
        let looks = SavedLook(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let desk = DeskController(adb: nil, server: nil, locator: { PhoneLocator(adb: $0) })
        return DockController(desk: desk, connector: PhoneConnector(looks: looks, clock: LinkTestClock()))
    }

    @Test("The menu opens the settings with Command-comma")
    func settings() throws {
        let item = try #require(MainMenu.make(for: dock()).items.first?.submenu?.items.first { $0.title == "Settings..." })
        #expect(item.keyEquivalent == "," && item.keyEquivalentModifierMask == .command)
    }

    @Test("A window that the real app did not make never opens the user's saved Home")
    func ownHome() {
        #expect(MirrorWindowController.homeStore().folder.path.hasPrefix(FileManager.default.temporaryDirectory.path))
    }

    @Test("The sheet is the whole window, and the picture keeps its place and an iPhone's corners")
    func sheet() {
        let bounds = CGRect(x: 0, y: 0, width: 352, height: 782)
        let layout = ChromeLayout(bounds: bounds, isFullScreen: false, isShown: false, edges: .sheet, corner: 16)
        #expect(layout.picture == CGRect(x: 6, y: 6, width: 340, height: 740) && layout.toolbar == bounds && layout.corner == 16)
        #expect(layout == ChromeLayout(bounds: bounds, isFullScreen: false, isShown: true, edges: .sheet, corner: 16))
        #expect(ChromeEdges.sheet.window(for: layout.picture.size) == bounds.size && ChromeEdges.sheet.picture(in: bounds.size) == layout.picture.size)
        let window = window()
        window.phoneLearned(name: nil, size: nil, resizes: false)
        #expect(window.chrome.picture.layer?.cornerRadius == (IPhoneShape.corner * window.scale.zoom).rounded())
        #expect(window.buttons == [.home, .recents, .quickSettings, .shelf] && window.chrome.toolbar.title == "")
    }

    @Test("The toolbar grows out of the phone, turns around from where it is, and can stay")
    func toolbar() throws {
        let window = window()
        let toolbar = window.chrome.toolbar
        toolbar.reducesMotion = { false }
        window.chrome.reveal.set(.pointer, true)
        let grow = try #require(toolbar.layer?.animation(forKey: "slide") as? CASpringAnimation)
        let start = try #require(grow.fromValue as? NSValue).caTransform3DValue
        #expect(abs(start.m11 * window.window.frame.width - window.chrome.picture.frame.width) < 0.01 && start.m41 == 6 && start.m42 == 6)
        #expect(grow.keyPath == "transform" && toolbar.isShown)
        toolbar.seen = { .init(slide: -0.5, opacity: 0.4) }
        window.chrome.reveal.hideNow()
        let back = try #require((toolbar.layer?.animation(forKey: "slide") as? CASpringAnimation)?.fromValue as? NSValue)
        #expect(back.caTransform3DValue.m41 == 3)
        window.keepToolbar(true)
        #expect(toolbar.isShown)
        window.chrome.reveal.hideNow()
        #expect(toolbar.isShown)
        window.keepToolbar(false)
        window.chrome.reveal.hideNow()
        #expect(!toolbar.isShown)
    }

    @Test("The session tells opened, live only with the first picture, broken, and lost")
    func session() async throws {
        let fake = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
        let window = window(fake)
        let seen = LinkBox<[ConnectFacts.Session]>([])
        window.onSession = { state in seen.edit { $0.append(state) } }
        window.mayStart = { false }
        window.restartIfLost()
        #expect(seen.value.isEmpty, "the connector does not want a session now")
        window.mayStart = { true }
        window.restartIfLost()
        window.received(.live)
        #expect(seen.value == [.starting, .opened])
        fake.onPicture?(try picture())
        #expect(await linkEventually { seen.value.last == .live })
        window.received(.reconnecting)
        window.received(.live)
        #expect(seen.value.suffix(2) == [.broken, .live])
        window.endSession()
        #expect(seen.value.last == ConnectFacts.Session.none && fake.stops == 1)
    }

    @Test("Without a picture the window is clear glass or wallpaper, and over a broken one the old picture stays")
    func screens() throws {
        let window = window()
        let connect = try #require(window.connect)
        window.show(ConnectScreen(ConnectFacts()))
        #expect(!connect.isHidden && window.surface.isHidden && window.chrome.isClear)
        var facts = ConnectFacts(phone: "Pixel", session: .broken)
        facts.waited = .seconds(2)
        window.show(ConnectScreen(facts))
        #expect(!window.surface.isHidden && !window.chrome.isClear && connect.screen?.background == .picture)
        window.show(nil)
        #expect(!window.surface.isHidden && connect.screen == nil)
    }

    @Test("Empty pictures of a new display do not count as the first one, unless nothing else comes")
    func emptyPictures() async throws {
        let count = LinkBox(0)
        let slow = FirstPicture(limit: .seconds(30)) { count.edit { $0 += 1 } }
        slow.wait()
        slow.came(try MirrorFrameSinkTests.empty())
        try await Task.sleep(for: .milliseconds(50))
        #expect(count.value == 0)
        slow.came(try MirrorFrameSinkTests.picture())
        slow.came(try MirrorFrameSinkTests.picture())
        #expect(await linkEventually { count.value == 1 })
        let quick = FirstPicture(limit: .milliseconds(20)) { count.edit { $0 += 1 } }
        quick.wait()
        quick.came(try MirrorFrameSinkTests.empty())
        #expect(await linkEventually { count.value == 2 })
    }

    @Test("The picture blurs before the connect screen covers it, and comes back blurred after \"Ready\"")
    func blurs() async throws {
        let fake = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
        let window = window(fake)
        let connect = try #require(window.connect)
        let frames = window.surface.frames
        window.surface.reducesMotion = { false }
        window.show(ConnectScreen(ConnectFacts()))
        window.restartIfLost()
        window.received(.live)
        fake.onPicture?(try MirrorFrameSinkTests.picture())
        #expect(await linkEventually { await MainActor.run { window.hasPicture } })
        // Nothing blurs where nobody sees it.
        #expect(window.surface.layer?.sublayers == nil)
        window.show(ConnectScreen(ConnectFacts(setUp: .done)))
        #expect(window.surface.isHidden)
        window.show(nil)
        #expect(!window.surface.isHidden && window.surface.layer?.sublayers?.count == 1)

        window.show(ConnectScreen(ConnectFacts()))
        #expect(frames.isBlurred && !window.surface.isHidden, "a hidden picture would leave a hole")
        connect.onCovered()
        #expect(window.surface.isHidden && window.chrome.isClear)
    }

    @Test("Closing the window ends its session, and the next one opens the last app")
    func reopen() {
        let dock = dock()
        let first = dock.makeWindow()
        #expect(first.connect?.screen?.title == "Connect your phone")
        first.lastApp = "com.example.app"
        first.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        #expect(dock.window == nil && dock.desk.openWindows.isEmpty)
        #expect(dock.makeWindow().lastApp == "com.example.app" && dock.desk.openWindows == [.main])
    }

    @Test("A locked Mac pauses, and that is no failure")
    func lock() {
        let dock = dock()
        dock.connector.change { $0.phone = "Pixel"; $0.isReachable = true }
        dock.connector.sessionChanged(.starting)
        #expect(dock.connector.wantsSession)
        dock.connector.pause(true)
        dock.connector.sessionChanged(.none)
        #expect(!dock.connector.wantsSession && dock.connector.facts.failures == 0 && dock.connector.screen?.title == "Paused")
        dock.pause(false)
        #expect(dock.connector.wantsSession)
    }

    @Test("Each key has one command, and commands that need a picture are off without one")
    func menu() throws {
        let dock = dock()
        let menu = MainMenu.make(for: dock)
        let items = menu.items.flatMap { $0.submenu?.items ?? [] }
        let keys = items.filter { !$0.keyEquivalent.isEmpty }.map { "\($0.keyEquivalentModifierMask.rawValue) \($0.keyEquivalent)" }
        #expect(Set(keys).count == keys.count)
        func item(_ title: String) throws -> CommandItem { try #require(items.compactMap { $0 as? CommandItem }.first { $0.title == title }) }
        for (title, key) in [("Home", "1"), ("App Switcher", "2"), ("Default Size", "0"), ("Phone's Shape", "9")] {
            let command = try item(title)
            #expect(command.keyEquivalent == key && !command.validateMenuItem(command))
        }
        let again = try item("Connect Again")
        #expect(again.validateMenuItem(again))
        #expect(!items.contains { $0.title.contains("Find an App") })
        // The old windows are in the debug menu, and off without a phone.
        let debug = try #require(items.first { $0.title == "Debug Windows" }?.submenu?.items.compactMap { $0 as? CommandItem })
        #expect(debug.count == 2 && debug.allSatisfy { !$0.validateMenuItem($0) && $0.state == .off })
    }

    @Test("Control-Command-Space and Globe-E open the emoji window: macOS leaves both to the Edit menu")
    func emoji() throws {
        let edit = try #require(MainMenu.make(for: dock()).items.first { $0.title == "Edit" }?.submenu)
        let items = edit.items.filter { $0.action == #selector(NSApplication.orderFrontCharacterPalette(_:)) }
        #expect(items.contains { $0.keyEquivalent == " " && $0.keyEquivalentModifierMask == [.control, .command] })
        #expect(items.contains { $0.keyEquivalent == "e" && $0.keyEquivalentModifierMask == .function && $0.allowsKeyEquivalentWhenHidden })
        // The phone's text input takes these. A menu command that finds no target would keep them from it.
        for key in ["c", "x", "v", "a", "z"] { #expect(!edit.items.contains { $0.keyEquivalent == key }) }
    }

    @Test("Details for a report hold no serial and no address")
    func details() {
        let dock = dock()
        dock.connector.change {
            $0.phone = "Pixel"
            $0.failure = .unreachable("192.168.1.9")
            $0.setUp = .failed("device 'SER1' not found")
        }
        #expect(!dock.details.contains("192.168") && !dock.details.contains("SER1") && dock.details.contains("unreachable"))
    }

    @Test("A place on a screen that is gone is not used")
    func place() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 860)
        let least = CGSize(width: 252, height: 402)
        let place = WindowPlace(frame: CGRect(x: 1000, y: 40, width: 352, height: 782), zoom: 0.75)
        #expect(place.usable(on: [screen], least: least) == place)
        #expect(WindowPlace(frame: place.frame.offsetBy(dx: 1440, dy: 0), zoom: 0.75).usable(on: [screen], least: least) == nil)
        #expect(WindowPlace(frame: place.frame, zoom: 90).usable(on: [screen], least: least) == nil)
        #expect(WindowPlace(frame: CGRect(x: 0, y: 0, width: 10, height: 10), zoom: 1).usable(on: [screen], least: least) == nil)
        let name = "mirror-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        place.save(to: defaults)
        #expect(WindowPlace.load(from: defaults) == place)
        WindowPlace.forget(in: defaults)
        #expect(WindowPlace.load(from: defaults) == nil)
    }

    @Test("The waves' shader compiles, and a dark wallpaper gets light letters")
    func backdrop() throws {
        if let device = MTLCreateSystemDefaultDevice() { _ = try device.makeLibrary(source: WaveView.shader, options: nil) }
        func plain(_ grey: CGFloat) throws -> CGImage {
            let context = try #require(CGContext(data: nil, width: 54, height: 117, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(CGColor(gray: grey, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 54, height: 117))
            return try #require(context.makeImage())
        }
        let (dark, bright) = (try plain(0.05), try plain(0.9))
        #expect(Backdrop(wallpaper: dark)?.isDark == true && Backdrop(wallpaper: bright)?.isDark == false)
        #expect(Backdrop(wallpaper: nil)?.isDark == false)
    }
}
