import AppKit
import ImageIO
import MirrorLink

/// Shows each state of the Dock app's window in a real window, and saves a picture of it. For a look by eye
/// after a change: glass needs a real window. Nothing here reaches a phone.
@MainActor
public final class ScreenGallery {
    private let folder: URL
    private let dock: DockController

    /// `wallpaper`: a JPEG, or nil for Mirror's own colours.
    public init(folder: URL, wallpaper: URL?) {
        self.folder = folder
        let looks = SavedLook(folder: folder.appendingPathComponent("saved"))
        let look = PhoneLook(corner: 21, wallpaper: wallpaper.flatMap { try? Data(contentsOf: $0) })
        try? looks.save(SavedPhone(name: "Pixel 7 Pro", screen: CGSize(width: 457, height: 990), look: look))
        dock = DockController(desk: DeskController(adb: nil, server: nil, locator: { PhoneLocator(adb: $0) }), connector: PhoneConnector(looks: looks))
        looks.forget()
    }

    public func run() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let window = dock.makeWindow()
        window.showMain(at: nil)
        for (name, facts) in Self.states {
            window.show(ConnectScreen(facts))
            try await Task.sleep(for: .milliseconds(1100))
            try save(window, as: name)
        }
        window.chrome.reveal.set(.keyboard, true)
        for time in [40, 60, 300] {
            try await Task.sleep(for: .milliseconds(time))
            try save(window, as: "toolbar-\(time)ms")
        }
        window.close()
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
            ("first-start", ConnectFacts()), ("set-up", facts { $0.setUp = .step(.pairing) }), ("set-up-done", facts { $0.setUp = .done }),
            ("wrong", facts { $0.isReachable = true; $0.failures = 3 }), ("paused", facts { $0.isPaused = true }),
        ]
    }

    /// macOS asks once whether this program may record the screen.
    private func save(_ window: MirrorWindowController, as name: String) throws {
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        let frame = window.window.frame.insetBy(dx: -40, dy: -40)
        let top = (window.window.screen ?? NSScreen.main)?.frame.maxY ?? 0
        capture.arguments = ["-x", "-R\(Int(frame.minX)),\(Int(top - frame.maxY)),\(Int(frame.width)),\(Int(frame.height))",
                             folder.appendingPathComponent("\(name).png").path]
        try capture.run()
        capture.waitUntilExit()
    }
}
