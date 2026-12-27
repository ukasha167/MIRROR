import AppKit
import MirrorLink

/// The settings and the menu bar panel, with an invented phone.
extension ScreenGallery {
    func showSettings() async throws {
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
    func showPanel(_ window: MirrorWindowController, _ files: [RecentFile]) async throws {
        let panel = MenuPanel(dock)
        let popover = NSPopover()
        popover.contentViewController = panel
        popover.show(relativeTo: window.chrome.bounds, of: window.chrome, preferredEdge: .maxX)
        panel.grid.show(files)
        try await Task.sleep(for: .milliseconds(700))
        if let shown = panel.view.window { try save(shown, as: "menu-panel") }
        popover.close()
        for percent in [0, 7, 42, 100] {
            let picture = StatusItem.ring(percent: percent, waits: false, side: 20)
            guard let data = picture.tiffRepresentation, let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { continue }
            try png.write(to: folder.appendingPathComponent("menu-ring-\(percent).png"))
        }
    }
}
