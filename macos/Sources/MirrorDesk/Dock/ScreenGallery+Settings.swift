import AppKit
import MirrorLink
import SwiftUI

/// The settings and the menu bar panel, with an invented phone.
extension ScreenGallery {
    func showSettings() async throws {
        for (hours, minutes) in [(75, 130), (50, 0), (27, 42), (3, 8)] {
            let start = Date(timeIntervalSinceNow: Double(-hours * 3600))
            dock.connector.history.begin(at: start)
            dock.connector.history.end(at: start + Double(minutes * 60))
        }
        dock.model.update()
        let window = SettingsWindow.make(dock.model)
        window.makeKeyAndOrderFront(nil)
        guard let tabs = window.contentViewController as? NSTabViewController else { return }
        for (index, pane) in SettingsWindow.Pane.allCases.enumerated() {
            tabs.selectedTabViewItemIndex = index
            try await Task.sleep(for: .milliseconds(600))
            try save(window, as: "settings-\(pane)")
        }
        window.close()
    }

    /// Under the phone's window, because a menu bar item would be the user's to see.
    /// Quick settings at the size of a phone and of a desktop, over a wallpaper of macOS.
    func showQuickSettings() async throws {
        let colours = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { place in
            NSGradient(colors: [.systemOrange, .systemPink, .systemIndigo])?.draw(in: place, angle: 60)
            return true
        }
        let cover = colours.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) } ?? Data()
        let song = NowPlayingItem(message: NowPlaying(
            active: true, playing: true, app: "com.example.music", appLabel: "Music", title: "Midnight City", artist: "M83", album: "Hurry Up",
            durationMs: 243_000, positionMs: 75_000, artwork: cover))
        for (name, size) in [("phone", CGSize(width: 353, height: 782)), ("small", CGSize(width: 260, height: 563)), ("between", CGSize(width: 507, height: 723)), ("desktop", CGSize(width: 1280, height: 800))] {
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let back = NSView(frame: CGRect(origin: .zero, size: size))
            back.wantsLayer = true
            back.layer?.contentsGravity = .resizeAspectFill
            let pictures = "/System/Library/Desktop Pictures"
            let files = (try? FileManager.default.contentsOfDirectory(atPath: pictures))?.filter { $0.hasSuffix(".heic") }.sorted() ?? []
            back.layer?.contents = wallpaper.flatMap { NSImage(contentsOf: $0) } ?? files.first.flatMap { NSImage(contentsOfFile: "\(pictures)/\($0)") } ?? colours
            let host = QuickSettingsHostView(frame: back.bounds)
            let picture = NSView(frame: back.bounds)
            picture.wantsLayer = true
            picture.layer?.contentsGravity = .resizeAspectFill
            picture.layer?.contents = back.layer?.contents
            back.addSubview(picture)
            back.addSubview(host)
            host.blur.place(under: host)
            window.contentView = back
            window.center()
            window.makeKeyAndOrderFront(nil)
            for state in ["on", "empty"] {
                host.model.reset()
                if state == "on" {
                    host.model.apply(QuickSettingsState(wifi: 1, bluetooth: 1, doNotDisturb: 0, flashlight: 0, brightness: 64, volume: 12))
                    host.model.nowPlaying = song
                } else {
                    host.model.apply(QuickSettingsState(wifi: 0, bluetooth: 1, doNotDisturb: 1, flashlight: 1, brightness: 20, volume: 60))
                    host.model.nowPlaying = nil
                }
                host.model.status = PhoneStatus(battery: 80, charging: false, wifi: 3, mobile: 2, clock24: true, timeZone: "")
                host.model.open()
                host.setShown(true, animated: false)
                try await Task.sleep(for: .milliseconds(700))
                try save(window, as: "quick-\(name)-\(state)")
            }
            window.close()
        }
        let hosting = NSHostingController(rootView: VStack(spacing: 14) {
            NowPlayingCard(item: song, onCommand: { _ in }, onSeek: { _ in })
            NowPlayingCard(item: NowPlayingItem(message: NowPlaying(
                active: true, playing: false, app: "com.example.radio", appLabel: "Radio", title: "A long title of a talk that does not fit in the row", artist: "",
                album: "", durationMs: 0, positionMs: 0, artwork: Data())), onCommand: { _ in }, onSeek: { _ in })
        }.padding(20).frame(width: MenuPanel.width))
        let sheet = GlassSheet(hosting)
        sheet.setContentSize(sheet.contentView?.fittingSize ?? .zero)
        sheet.center()
        sheet.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(600))
        try save(sheet, as: "now-playing")
        sheet.close()
    }

    /// The sheets of the pills in the menu bar, light and dark.
    func showLiveUpdates() async throws {
        func notice(_ kind: NotificationKind, _ app: String, _ title: String, _ text: String, _ actions: [String], _ status: String, _ progress: UInt8, _ colour: UInt32) -> LiveUpdateItem {
            LiveUpdateItem(notice: PhoneNoticeItem(message: PhoneNotification(
                key: app, app: app, appLabel: app, title: title, text: text, timestampMs: 0, kind: kind, clearable: false, replyLabel: "",
                actions: actions.joined(separator: "\n"), liveStatus: status, progress: progress, chronometerEndMs: 0, accentColor: colour, icon: Data(),
                redacted: false, quiet: true)))
        }
        for (name, update) in [
            ("backup", notice(.liveUpdate, "Messages", "Backup in progress", "Uploading: 33 MB of 42 MB (78%)", [], "", 78, 0xFF1D_AA61)),
            ("ride", notice(.liveUpdate, "Rides", "Your driver is near", "Silver Prius", ["Call Driver"], "4 min", 72, 0xFF00_0000)),
            ("call", notice(.ongoingCall, "Phone", "Sara", "Ongoing call via Example", ["Hang Up", "Speaker", "Mute"], "Ongoing call via Example", 255, 0xFF1B_3A6B)),
        ] {
            for look in [NSAppearance.Name.aqua, .darkAqua] {
                let hosting = NSHostingController(rootView: LiveUpdateSheet(update: update, onAction: { _ in }, onOpen: {}, onTalk: {}))
                let sheet = GlassSheet(hosting)
                sheet.appearance = NSAppearance(named: look)
                sheet.setContentSize(sheet.contentView?.fittingSize ?? .zero)
                sheet.center()
                sheet.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(500))
                try save(sheet, as: "live-\(name)-\(look == .aqua ? "light" : "dark")")
                sheet.close()
            }
        }
    }

    func showPanel(_ window: MirrorWindowController, _ files: [RecentFile]) async throws {
        let panel = MenuPanel(dock)
        let sheet = GlassSheet(panel)
        sheet.show(under: window.chrome.toolbar)
        panel.grid.show(files)
        try await Task.sleep(for: .milliseconds(700))
        try save(sheet, as: "menu-panel")
        sheet.close()
        for percent in [0, 7, 42, 100] {
            let picture = StatusItem.ring(percent: percent, waits: false, side: 20)
            guard let data = picture.tiffRepresentation, let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { continue }
            try png.write(to: folder.appendingPathComponent("menu-ring-\(percent).png"))
        }
    }
}
