import AppKit
import CoreVideo
import ImageIO
import MirrorLink
import MirrorRenderer

/// Shows each state of the Dock app's window in a real window, and saves a picture of it. For a look by eye
/// after a change: glass needs a real window. Nothing here reaches a phone.
@MainActor
public final class ScreenGallery {
    let folder: URL
    let dock: DockController

    let wallpaper: URL?
    /// `wallpaper`: a JPEG, or nil for Mirror's own colours.
    public init(folder: URL, wallpaper: URL?) {
        self.folder = folder
        let looks = SavedLook(folder: folder.appendingPathComponent("saved"))
        self.wallpaper = wallpaper
        let look = PhoneLook(corner: 21, wallpaper: wallpaper.flatMap { try? Data(contentsOf: $0) })
        try? looks.save(SavedPhone(name: "Pixel 7 Pro", screen: CGSize(width: 457, height: 990), look: look))
        dock = DockController(desk: DeskController(adb: nil, server: nil, locator: { PhoneLocator(adb: $0) }), connector: PhoneConnector(looks: looks))
        looks.forget()
    }

    public func runControls() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try await showQuickSettings()
        try await showQuickInWindow()
        try await showLiveUpdates()
    }

    public func run() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try await showQuickSettings()
        let window = dock.makeWindow()
        window.showMain(at: nil)
        for (name, facts) in Self.states {
            window.show(ConnectScreen(facts))
            try await Task.sleep(for: .milliseconds(1100))
            try save(window, as: name)
        }
        try await showBars(window)
        window.chrome.reveal.set(.keyboard, true)
        for time in [40, 60, 300] {
            try await Task.sleep(for: .milliseconds(time))
            try save(window, as: "toolbar-\(time)ms")
        }
        try await showShelf(window)
        try await showSettings()
        try await showLiveUpdates()
        window.close()
    }

    /// The Recents shelf with invented files.
    private func showShelf(_ window: MirrorWindowController) async throws {
        guard window.openDrawer(dock.desk.share), let shelf = window.drawer else { return }
        shelf.grid.show(["Holiday.jpg", "Screenshot_20261226-101500.png", "Film.mp4", "Tickets.pdf", "Notes.txt"].enumerated().map {
            RecentFile(request: 1, file: UUID(), name: $1, mime: ShareOffer.mime(of: URL(fileURLWithPath: $1)), size: 1, modifiedMs: UInt64($0))
        })
        for time in [60, 60, 80, 800] {
            try await Task.sleep(for: .milliseconds(time))
            try save(window, as: time == 800 ? "recent-files" : "drawer-\(Int(shelf.share.value * 100))")
        }
        let picture = URL(fileURLWithPath: "/System/Library/Desktop Pictures/Solid Colors/Teal.png")
        dock.desk.transfers.update(
            .init(name: "Trip.mov", toPhone: true, done: 70, total: 100, place: picture), .init(name: "Waiting.pdf", toPhone: true, total: 40),
            .init(name: "Film.mp4", toPhone: false, done: 30, total: 100, file: shelf.grid.files[2].file))
        try await Task.sleep(for: .milliseconds(900))
        try save(window, as: "files-moving")
        window.closeDrawer()
        try await Task.sleep(for: .milliseconds(900))
        try save(window, as: "toolbar-ring")
        try await showPanel(window, shelf.grid.files)
        dock.desk.transfers.jobs.forEach { dock.desk.transfers.end($0.id) }
    }

    /// The Mac's own parts over a picture of one colour, light and dark.
    private func showBars(_ window: MirrorWindowController) async throws {
        window.show(nil)
        window.learned(PhoneBars(hole: PhoneLook.Hole(x: 206, y: 0, width: 46, height: 45)))
        window.received(.bars(BarsReserved(outcome: .done, detail: "")))
        window.received(.status(PhoneStatus(battery: 80, charging: false, wifi: 3, mobile: 2, clock24: true, timeZone: "")))
        window.received(.front(FrontApp(task: 1, app: "com.example.app", label: "Example", hidesTopBar: false, hidesBottomBar: false)))
        for (name, grey) in [("bars-dark", UInt8(40)), ("bars-light", 230)] {
            if let picture = Self.picture(grey) { window.surface.frames.submit(pixelBuffer: picture) }
            window.seen(PictureGlance(topIsLight: grey > 125, bottomIsLight: grey > 125))
            try await Task.sleep(for: .milliseconds(500))
            try save(window, as: name)
        }
        window.chip.show(file: "Holiday photo.jpg", type: .jpeg, onChoice: { _ in })
        try await Task.sleep(for: .milliseconds(600))
        try save(window, as: "file-saved")
        window.chip.show(problem: "Film.mp4 was not sent. " + Advice.of(FileTransferFailure.noSpace("")).text)
        try await Task.sleep(for: .milliseconds(600))
        try save(window, as: "file-failed")
        window.chip.hide()
        window.received(.style(PhoneStyle(textScale: 115, batteryPercent: true, backArrow: 0xFFD7_E3FF, backDisc: 0xFF3B_4858)))
        for (name, distance) in [("back-begins", CGFloat(12)), ("back-goes", 40), ("back-far", 250)] {
            window.backSwipe(.moved(fromLeft: true, distance: distance, y: 300, goesBack: distance > 16))
            try await Task.sleep(for: .milliseconds(500))
            try save(window, as: name)
        }
        window.backSwipe(.ended(goesBack: false))
        window.homeBar(.moved(CGVector(dx: 30, dy: 200)))
        try save(window, as: "home-drag")
        window.homeBar(.ended(.nothing))
        try await Task.sleep(for: .milliseconds(600))
        if let picture = Self.picture(16) { window.surface.frames.submit(pixelBuffer: picture) }
        window.seen(PictureGlance(isBlack: true))
        window.received(.hidden(HiddenResult(task: 1, hidden: true)))
        try await Task.sleep(for: .milliseconds(500))
        try save(window, as: "hidden")
        window.received(.appOnPhone(AppOnPhone(task: 1, app: "com.example.app", label: "Music", icon: Data())))
        try await Task.sleep(for: .milliseconds(500))
        try save(window, as: "in-use")
    }

    static func picture(_ grey: UInt8) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 128, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &made)
        guard let made, CVPixelBufferLockBaseAddress(made, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        for (plane, value) in [(0, Int32(grey)), (1, 128)] {
            guard let base = CVPixelBufferGetBaseAddressOfPlane(made, plane) else { return nil }
            memset(base, value, CVPixelBufferGetBytesPerRowOfPlane(made, plane) * CVPixelBufferGetHeightOfPlane(made, plane))
        }
        return made
    }

    private static var states: [(String, ConnectFacts)] {
        func facts(_ change: (inout ConnectFacts) -> Void) -> ConnectFacts {
            var facts = ConnectFacts(phone: "Pixel 7 Pro", lastSeen: Date())
            change(&facts)
            return facts
        }
        func away(_ failure: LinkFailure, _ change: @escaping (inout ConnectFacts) -> Void = { _ in }) -> ConnectFacts {
            facts { $0.failure = failure; $0.waited = .seconds(6); change(&$0) }
        }
        return [
            ("connecting", facts { $0.isSearching = true }),
            ("connecting-half", facts { $0.isReachable = true; $0.session = .starting; $0.waited = .seconds(5) }),
            ("connecting-long", facts { $0.isSearching = true; $0.failure = .refused(""); $0.waited = .seconds(11) }),
            ("not-nearby", away(.notConnected)), ("plug-in", away(.refused(""))), ("blocked-by-macos", away(.localNetworkDenied)),
            ("other-wifi", away(.notConnected) { $0.network = .other }),
            ("pair-again", away(.helper(.unpaired)) { $0.cable = .ready }),
            ("charging", facts { $0.cable = .chargingOnly }), ("allow", facts { $0.cable = .notAllowed }),
            ("cable-lost", facts { $0.cable = .lost }),
            ("first-start", ConnectFacts()), ("qr-code", ConnectFacts(code: PairingCode().text)), ("set-up", facts { $0.setUp = .step(.pairing) }), ("set-up-done", facts { $0.setUp = .done }),
            ("wrong", facts { $0.isReachable = true; $0.failures = 3 }), ("paused", facts { $0.isPaused = true }),
        ]
    }

    /// macOS asks once whether this program may record the screen.
    func save(_ window: MirrorWindowController, as name: String) throws { try save(window.window, as: name) }

    func save(_ window: NSWindow, as name: String) throws {
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // By window, never by a part of the screen: another program can be in front.
        capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", folder.appendingPathComponent("\(name).png").path]
        try capture.run()
        capture.waitUntilExit()
    }
}
