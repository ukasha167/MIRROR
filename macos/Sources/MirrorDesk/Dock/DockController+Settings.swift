import AppKit
import MirrorRenderer

/// The settings window, and what the user chose there.
extension DockController {
    static let toolbarKey = "MirrorWindow.toolbar"
    static let clipboardKey = "Clipboard.sync"
    static let settingKeys = [
        toolbarKey, clipboardKey, StatusItem.key, MotionSettings.key,
        ScrollSettings.directionKey, ScrollSettings.speedKey, SessionAuthPolicy.key,
    ] + ContinuityPreferences.allKeys

    func showSettings() {
        let settings = self.settings ?? SettingsWindow.make(model)
        self.settings = settings
        settings.makeKeyAndOrderFront(nil)
        // The menu bar panel can ask while another app is in front.
        NSApp?.activate()
    }

    func resetSettings(in defaults: UserDefaults = .standard) {
        keepsToolbar = false
        desk.clipboardEnabled = true
        Self.settingKeys.forEach(defaults.removeObject)
        if defaults === UserDefaults.standard { desk.continuity.preferences.reset() }
        NotificationCenter.default.post(name: MotionSettings.didChange, object: nil)
        NotificationCenter.default.post(name: SessionAuthPolicy.didChange, object: nil)
    }

    /// Only the real app calls it: tests must not change the user's choice.
    func keepClipboardChoice(in defaults: UserDefaults = .standard) {
        if defaults.object(forKey: Self.clipboardKey) as? Bool == false { desk.clipboardEnabled = false }
        clipboardChoice = desk.$clipboardEnabled.dropFirst().sink { defaults.set($0, forKey: Self.clipboardKey) }
    }
}
