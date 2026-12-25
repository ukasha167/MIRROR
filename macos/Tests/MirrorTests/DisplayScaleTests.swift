import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// From the size of a window to the size of the phone's display. No window goes on screen.
@MainActor
@Suite("Size and layout of the display", .timeLimit(.minutes(1)))
struct DisplayScaleTests {
    private typealias FakeSession = MirrorWindowStatusTests.FakeSession
    private let session = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
    private let pixel = CGSize(width: 1080 * 160 / 420.0, height: 2340 * 160 / 420.0)

    private func window(phoneShape: Bool, app: PhoneApp? = nil) -> MirrorWindowController {
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "SER1", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "/usr/bin/false",
            serverPath: "", mode: .defaultDesk, app: app, phoneShape: phoneShape, phoneSize: pixel, session: session)
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        window.sizeDeskWindow()
        window.startSession()
        window.received(.live)
        return window
    }

    /// The width in dp that Android lays the apps out for.
    private func width(_ window: MirrorWindowController) -> Int {
        guard case .desk(let width, _, let dpi) = window.currentMode else { return 0 }
        return width * 160 / dpi
    }

    private func drag(_ window: MirrorWindowController, to width: CGFloat) {
        window.window.setContentSize(ChromeEdges.pill.window(for: CGSize(width: width, height: 700)))
    }

    @Test("Points become even pixels, at most 2560 on the long side, and the density follows")
    func display() {
        let scale = DisplayScale.window
        #expect(scale.display(for: CGSize(width: 1100, height: 688)) == ResizeDisplay(width: 1650, height: 1032, dpi: 240))
        #expect(scale.display(for: CGSize(width: 801, height: 501)) == ResizeDisplay(width: 1200, height: 750, dpi: 240))
        // Still one dp for each point.
        #expect(scale.display(for: CGSize(width: 3000, height: 1500)) == ResizeDisplay(width: 2560, height: 1280, dpi: 137))
        // The phone would end the connection over a density below 72.
        var small = scale
        small.zoom = 0.5
        #expect(small.display(for: CGSize(width: 6000, height: 2000)).dpi == 72)
        #expect(scale.display(for: .zero) == ResizeDisplay(width: 320, height: 320, dpi: 240))
    }

    @Test("The display has the phone's own density at every size and zoom, and the layout stays")
    func phoneDensity() {
        var scale = DisplayScale.phone
        scale.phoneDpi = 378
        for zoom in [0.5, 0.74, 1, 1.6] {
            scale.zoom = zoom
            let display = scale.display(for: CGSize(width: 457 * zoom, height: 990 * zoom))
            #expect(display.dpi == 378 && display.width == 1080 && abs(Int(display.height) - 2339) <= 1)
        }
        // More dp than fit into 2560 pixels.
        scale.zoom = 1
        let wide = scale.display(for: CGSize(width: 1400, height: 800))
        #expect(wide.width <= 2560 && wide.dpi == 292)
    }

    @Test("A running session gets the phone's density as soon as it is known")
    func learnsDensity() async {
        let window = window(phoneShape: true)
        window.phoneLearned(name: nil, size: nil, dpi: 378, corner: nil, resizes: false)
        #expect(await linkEventually { session.resizes.last?.dpi == 378 })
        withExtendedLifetime(window) {}
    }

    @Test("A phone window opens with the phone's own layout, whole on the screen, and without the Mac's dock")
    func phone() {
        let window = window(phoneShape: true)
        let picture = window.chrome.picture.frame.size
        #expect(picture == CGSize(width: 337, height: 731) && window.surface.frame.size == picture)
        #expect(width(window) == 411 && window.window.title == "Pixel 7 Pro")
        #expect(DisplayScale.phonePicture(pixel, on: CGSize(width: 2560, height: 1400)) == pixel)
    }

    @Test("A drag changes the layout: phone, tablet, widest", arguments: [true, false])
    func drag(phoneShape: Bool) {
        let window = window(phoneShape: phoneShape)
        let zoom = window.scale.zoom
        for dp in [500, 700, 1000] {
            drag(window, to: CGFloat(dp) * zoom)
            #expect(abs(width(window) - dp) <= 2)
        }
        #expect(window.scale.zoom == zoom)
    }

    @Test("Cmd-plus and Cmd-minus keep the layout, within limits", arguments: [true, false])
    func zoom(phoneShape: Bool) {
        let window = window(phoneShape: phoneShape)
        let (dp, start) = (width(window), window.chrome.picture.frame.width)
        for shortcut in [WindowShortcut.smaller, .smaller, .larger, .smaller, .smaller, .smaller, .smaller, .smaller] {
            window.perform(shortcut)
            #expect(abs(width(window) - dp) <= dp / 200)
        }
        #expect(window.chrome.picture.frame.width < start * 0.8)
        #expect(window.scale.zoom >= 0.499)
        for _ in 0..<20 { window.perform(.larger) }
        #expect(abs(width(window) - dp) <= dp / 200 && window.window.frame.height <= 860)
    }

    @Test("Cmd-minus never enlarges a window, also when a small screen made it open below the least zoom")
    func smallScreen() {
        let window = window(phoneShape: true)
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1024, height: 500) }
        window.sizeDeskWindow()
        let (width, zoom) = (window.chrome.picture.frame.width, window.scale.zoom)
        #expect(zoom < DisplayScale.zooms.lowerBound)
        window.perform(.smaller)
        #expect(window.chrome.picture.frame.width <= width && window.scale.zoom <= zoom)
    }

    @Test("Cmd-9 gives every window the phone's shape, and Cmd-0 the one it opened with")
    func returns() async {
        let maps = PhoneApp(name: "Maps", package: "com.example.maps", isSystem: false)
        let windows = [(window(phoneShape: true), "phone"), (window(phoneShape: false), "desk"), (window(phoneShape: false, app: maps), "app")]
        for (window, name) in windows {
            let (start, dp) = (window.chrome.picture.frame.size, width(window))
            drag(window, to: 900)
            window.perform(.phoneSize)
            let video = window.surface.bounds.size
            #expect(abs(width(window) - 411) <= 1 && abs(video.height / video.width - pixel.height / pixel.width) < 0.01, "\(name)")
            window.perform(.larger)
            window.perform(.defaultSize)
            #expect(window.chrome.picture.frame.size == start && width(window) == dp, "\(name)")
        }
        #expect(await linkEventually { session.resizes.count == 3 })
        withExtendedLifetime(windows) {}
    }

    @Test("Full screen shows more, and the keys for the size wait until it ends")
    func fullScreen() {
        let window = window(phoneShape: true)
        window.windowWillEnterFullScreen(Notification(name: NSWindow.willEnterFullScreenNotification))
        let (zoom, frame) = (window.scale.zoom, window.window.frame)
        for shortcut in [WindowShortcut.larger, .smaller, .phoneSize, .defaultSize] { window.perform(shortcut) }
        #expect(window.scale.zoom == zoom && window.window.frame == frame)
    }
}
