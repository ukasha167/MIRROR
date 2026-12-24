import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The toolbar on its window. No window goes on screen.
@MainActor
@Suite("Toolbar: the view", .timeLimit(.minutes(1)))
struct ChromeViewTests {
    private typealias FakeSession = MirrorWindowStatusTests.FakeSession
    private let session = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)

    private func window(_ mode: MirrorMode = .panelOff, app: PhoneApp? = nil) -> MirrorWindowController {
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "SER1", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "/usr/bin/false",
            serverPath: "", mode: mode, app: app, session: session)
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        if window.isDesk { window.sizeDeskWindow() }
        window.received(.live)
        if mode == .panelOff { window.received(.size(CGSize(width: 886, height: 1920))) }
        window.chrome.toolbar.reducesMotion = { false }
        return window
    }

    private func key(_ window: MirrorWindowController, _ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    /// The view that a click at this place of the content reaches, title bar included.
    private func hit(_ window: MirrorWindowController, _ x: CGFloat, fromTop y: CGFloat) -> NSView? {
        window.chrome.superview?.hitTest(CGPoint(x: x, y: window.window.frame.height - y))
    }

    @Test("The window has no title bar buttons, keeps the phone's shape, and is still an ordinary window")
    func ordinary() {
        let window = window()
        let picture = window.chrome.picture.frame
        #expect(window.surface.superview === window.chrome.picture && abs(picture.width / picture.height - 886.0 / 1920) < 0.003)
        #expect(window.window.frame.height == picture.height + ChromeLayout.strip)
        #expect(window.window.styleMask.isSuperset(of: [.titled, .closable, .miniaturizable, .resizable]))
        #expect(!window.window.isOpaque && window.window.titleVisibility == .hidden && window.window.title == "Pixel 7 Pro")
        #expect(!window.window.hasShadow, "macOS would work it out again for each video frame")
        #expect(window.window.standardWindowButton(.closeButton)?.isHidden == true)
        #expect(window.chrome.picture.layer?.cornerRadius == ChromeLayout.corner && window.chrome.picture.layer?.borderWidth == 1)
        #expect(window.surface.registeredDraggedTypes == [.fileURL])
    }

    @Test("Clicks reach the buttons and the picture, not the hidden title bar")
    func clicks() throws {
        for mode in [MirrorMode.panelOff, .defaultDesk] {
            let window = window(mode)
            window.apps.launcherShown = false
            window.chrome.layoutSubtreeIfNeeded()
            let toolbar = window.chrome.toolbar
            #expect(hit(window, 80, fromTop: ChromeLayout.strip + 10) === window.surface)
            let centers = toolbar.controls.map { $0.convert(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: nil) }
            for center in centers { #expect(hit(window, center.x, fromTop: window.window.frame.height - center.y)?.isDescendant(of: toolbar) != true) }
            toolbar.show(true)
            for (control, center) in zip(toolbar.controls, centers) {
                #expect(hit(window, center.x, fromTop: window.window.frame.height - center.y) === control)
            }
        }
    }

    @Test("It slides 44 points with a fade. With Reduce Motion it only fades")
    func motion() throws {
        let toolbar = window().chrome.toolbar
        let layer = try #require(toolbar.layer)
        func animation(_ key: String) -> CASpringAnimation? { layer.animation(forKey: key) as? CASpringAnimation }
        toolbar.show(true)
        let slide = try #require(animation("slide"))
        #expect(slide.fromValue as? CGFloat == -44 && slide.toValue as? CGFloat == 0)
        #expect(abs(slide.perceptualDuration - 0.3) < 0.001 && abs(slide.bounce - 0.1) < 0.001)
        #expect(animation("fade")?.toValue as? Float == 1 && toolbar.alphaValue == 1)
        // The pointer left and came back while it was half way.
        toolbar.seen = { .init(slide: -20, opacity: 0.6) }
        toolbar.show(false)
        #expect(animation("slide")?.fromValue as? CGFloat == -20 && animation("slide")?.toValue as? CGFloat == -44)
        #expect(animation("fade")?.fromValue as? Float == 0.6 && toolbar.alphaValue == 0)
        toolbar.seen = { .init(slide: -31, opacity: 0.3) }
        toolbar.show(true)
        #expect(animation("slide")?.fromValue as? CGFloat == -31 && animation("slide")?.toValue as? CGFloat == 0)
        toolbar.reducesMotion = { true }
        toolbar.show(false)
        #expect(animation("slide") == nil && animation("fade") != nil)
    }

    @Test("Each button has a name, and VoiceOver can press it while the toolbar is hidden")
    func voiceOver() throws {
        let window = window(.defaultDesk)
        window.received(.display(7))
        let toolbar = window.chrome.toolbar
        #expect(!toolbar.isShown && !toolbar.isHiddenOrHasHiddenAncestor)
        let cells = toolbar.controls.compactMap(\.cell)
        #expect(cells.map { $0.accessibilityLabel() } == ["Close", "Minimize", "Zoom", "Back", "Home", "App switcher", "Open an app"])
        #expect(cells.allSatisfy { $0.isAccessibilityElement() && $0.accessibilityRole() == .button })
        #expect(cells.prefix(3).map { $0.accessibilitySubrole() } == [.closeButton, .minimizeButton, .zoomButton])
        #expect(toolbar.accessibilityRole() == .toolbar && toolbar.accessibilityLabel() == "Toolbar")
        #expect(window.window.accessibilityCloseButton() as? NSCell === cells[0])
        // What VoiceOver walks: from the content view down to the button.
        func finds(_ element: Any, _ cell: NSCell) -> Bool {
            element as? NSCell === cell || ((element as? NSAccessibilityProtocol)?.accessibilityChildren() ?? []).contains { finds($0, cell) }
        }
        for cell in cells { #expect(finds(window.chrome, cell), "\(cell.accessibilityLabel() ?? "")") }
        let homes = session.homes.count
        // It returns false for every AppKit button, pressed or not.
        _ = cells[4].accessibilityPerformPress()
        #expect(session.homes.count == homes + 1)
    }

    @Test("Option-Cmd-T gives the toolbar the keyboard, and Escape or a button gives it back to the picture")
    func keyboard() throws {
        let window = window()
        let (toolbar, reveal) = (window.chrome.toolbar, window.chrome.reveal)
        window.window.makeFirstResponder(window.surface)
        let open = try key(window, "t", 17, [.command, .option])
        #expect(window.window.performKeyEquivalent(with: open))
        #expect(reveal.isShown && window.window.firstResponder === toolbar.phoneButtons[0])
        for (code, index) in [(124, 1), (48, 2), (123, 1), (123, 0), (123, 6), (124, 0)] as [(UInt16, Int)] {
            window.window.firstResponder?.keyDown(with: try key(window, "", code))
            #expect(window.window.firstResponder === (toolbar.phoneButtons + toolbar.windowButtons.buttons)[index])
        }
        window.window.firstResponder?.keyDown(with: try key(window, "", 53))
        #expect(window.window.firstResponder === window.surface)
        let before = session.sent.count
        _ = window.window.performKeyEquivalent(with: open)
        window.window.firstResponder?.keyDown(with: try key(window, "\r", 36))
        #expect(window.window.firstResponder === window.surface)
        #expect(Array(session.sent.dropFirst(before)) == ScrcpyControlEncoder.tapKeycode(ScrcpyControlEncoder.AndroidKeyCode.back.rawValue))
    }

    @Test("Cmd-1 and Cmd-2 go to the phone, and not to a window of one app")
    func shortcuts() throws {
        let phone = window()
        #expect(phone.window.performKeyEquivalent(with: try key(phone, "1", 18, .command)))
        #expect(session.sent.suffix(2) == ScrcpyControlEncoder.tapKeycode(ScrcpyControlEncoder.AndroidKeyCode.home.rawValue))
        let desk = window(.defaultDesk)
        desk.received(.display(7))
        #expect(desk.window.performKeyEquivalent(with: try key(desk, "2", 19, .command)))
        #expect(session.asked.count == 1)
        let solo = window(.defaultDesk, app: PhoneApp(name: "Maps", package: "com.example.maps", isSystem: false))
        #expect(!solo.window.performKeyEquivalent(with: try key(solo, "1", 18, .command)))
        #expect(solo.chrome.toolbar.phoneButtons.map { $0.cell?.accessibilityLabel() } == ["Back"] && solo.chrome.toolbar.title == "Maps")
    }

    @Test("Cmd-plus, minus and 0 change the size and keep the shape")
    func sizes() {
        let window = window()
        let start = window.chrome.picture.frame.size
        window.perform(.smaller)
        let small = window.chrome.picture.frame.size
        #expect(abs(small.width - start.width / 1.15) <= 1 && abs(small.width / small.height - 886.0 / 1920) < 0.003)
        for _ in 0..<20 { window.perform(.smaller) }
        #expect(window.chrome.picture.frame.width == ChromeLayout.minWidth)
        window.perform(.defaultSize)
        #expect(window.chrome.picture.frame.size == start)
        for _ in 0..<20 { window.perform(.larger) }
        #expect(window.window.frame.height <= window.screenFrame.height && window.chrome.picture.frame.height > start.height)
        // The same picture size again, as after a reconnect, leaves the user's size alone.
        let large = window.window.frame
        window.received(.size(CGSize(width: 886, height: 1920)))
        #expect(window.window.frame == large)
        let desk = self.window(.defaultDesk)
        for _ in 0..<20 { desk.perform(.smaller) }
        #expect(desk.chrome.picture.frame.width >= 480 && desk.chrome.picture.frame.height >= 360)
    }

    @Test("A weak signal brings the toolbar out with its text")
    func weak() {
        let window = window()
        window.received(.weak)
        #expect(window.chrome.reveal.isShown && window.chrome.toolbar.subtitle == "Weak signal")
        window.received(.live)
        #expect(window.chrome.toolbar.subtitle.isEmpty)
        window.windowWillMiniaturize(Notification(name: NSWindow.willMiniaturizeNotification))
        #expect(!window.chrome.reveal.isShown)
    }

    @Test("In full screen the picture has square corners and all the room, and the toolbar lies over it")
    func fullScreen() {
        let window = window()
        window.windowWillEnterFullScreen(Notification(name: NSWindow.willEnterFullScreenNotification))
        let chrome = window.chrome
        #expect(chrome.picture.frame == chrome.bounds && chrome.picture.layer?.cornerRadius == 0 && chrome.picture.layer?.borderWidth == 0)
        chrome.reveal.set(.pointer, true)
        #expect(chrome.subviews.firstIndex(of: chrome.toolbar)! > chrome.subviews.firstIndex(of: chrome.picture)!)
        #expect((chrome.toolbar.layer?.animation(forKey: "slide") as? CASpringAnimation)?.fromValue as? CGFloat == 44)
        window.windowWillExitFullScreen(Notification(name: NSWindow.willExitFullScreenNotification))
        #expect(!chrome.reveal.isShown && chrome.picture.layer?.cornerRadius == ChromeLayout.corner)
        #expect(chrome.subviews.firstIndex(of: chrome.toolbar)! < chrome.subviews.firstIndex(of: chrome.picture)!)
    }

    @Test("A phone that turned in full screen gives the window its new shape afterwards. Otherwise the size stays")
    func turnedInFullScreen() {
        let window = window()
        window.perform(.smaller)
        let small = window.window.frame
        for (size, isSame) in [(CGSize(width: 886, height: 1920), true), (CGSize(width: 1920, height: 886), false)] {
            window.windowWillEnterFullScreen(Notification(name: NSWindow.willEnterFullScreenNotification))
            window.received(.size(size))
            window.windowWillExitFullScreen(Notification(name: NSWindow.willExitFullScreenNotification))
            (window as NSWindowDelegate).windowDidExitFullScreen?(Notification(name: NSWindow.didExitFullScreenNotification))
            let picture = window.chrome.picture.frame
            #expect(abs(picture.width / picture.height - size.width / size.height) < 0.02, "\(picture)")
            #expect((window.window.frame == small) == isSame)
        }
    }

    @Test("A closed window lets go of its views")
    func memory() async {
        weak var chrome: ChromeView?
        autoreleasepool {
            let window = window()
            chrome = window.chrome
            window.chrome.reveal.set(.pointer, true)
            window.window.close()
        }
        #expect(await mainEventually { chrome == nil })
    }
    /// Set `MIRROR_RENDER` to a folder to look at the pictures. Glass and the desktop behind it exist
    /// only on screen, so plain colours stand in for both.
    @Test("Looks right in light and dark", arguments: [NSAppearance.Name.aqua, .darkAqua])
    func renders(_ name: NSAppearance.Name) throws {
        let isLight = name == .aqua
        let app = PhoneApp(name: "An app whose name is far too long for this window", package: "com.example.app", isSystem: false)
        for (kind, window) in [("phone", window()), ("desk", window(.defaultDesk)), ("app", window(.defaultDesk, app: app)), ("small", window())] {
            let (chrome, toolbar) = (window.chrome, window.chrome.toolbar)
            window.window.appearance = NSAppearance(named: name)
            if kind == "small" { for _ in 0..<20 { window.perform(.smaller) } }
            if kind != "desk", let screen = NSImage(data: SwitcherSamples.screen(hue: 0.6, width: 443, height: 960)) {
                // The real picture is the contents of a layer, which AppKit does not draw here.
                let picture = NSImageView(image: screen)
                picture.imageScaling = .scaleAxesIndependently
                window.pin(picture, in: window.surface)
                picture.setContentCompressionResistancePriority(.init(1), for: .horizontal)
                picture.setContentCompressionResistancePriority(.init(1), for: .vertical)
            }
            if kind == "phone" { window.received(.weak) }
            if kind == "app" { toolbar.windowButtons.mouseEntered(with: try key(window, "", 0)) }
            toolbar.windowButtons.isActive = { kind != "small" }
            toolbar.show(true)
            window.window.layoutIfNeeded()
            let size = chrome.bounds.size
            let bitmap = try #require(chrome.bitmapImageRepForCachingDisplay(in: chrome.bounds))
            chrome.cacheDisplay(in: chrome.bounds, to: bitmap)
            let views = try #require(bitmap.cgImage)
            let file = SwitcherSamples.file(.png, width: Int(size.width) * 2 + 80, height: Int(size.height) * 2 + 80) { context in
                context.scaleBy(x: 2, y: 2)
                context.setFillColor(isLight ? CGColor(red: 0.72, green: 0.80, blue: 0.88, alpha: 1) : CGColor(red: 0.13, green: 0.16, blue: 0.22, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: size.width + 40, height: size.height + 40))
                context.translateBy(x: 20, y: 20)
                context.setFillColor(isLight ? CGColor(gray: 1, alpha: 0.6) : CGColor(gray: 0.35, alpha: 0.6))
                context.addPath(CGPath(roundedRect: toolbar.frame, cornerWidth: 22, cornerHeight: 22, transform: nil))
                context.fillPath()
                context.draw(views, in: CGRect(origin: .zero, size: size))
            }
            let picture = try #require(NSBitmapImageRep(data: file))
            // The corner of the picture is cut, and the strip beside the toolbar's end is clear.
            #expect(picture.colorAt(x: 42, y: picture.pixelsHigh - 42) == picture.colorAt(x: 2, y: 2))
            #expect(picture.colorAt(x: 41, y: 41) == picture.colorAt(x: 2, y: 2))
            if let folder = ProcessInfo.processInfo.environment["MIRROR_RENDER"] {
                try file.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(kind)-\(isLight ? "light" : "dark").png"))
            }
        }
    }
}
