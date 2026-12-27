import AppKit

/// Increase Contrast in System Settings, under Accessibility. macOS's own controls and glass follow it by themselves.
/// This is for what Mirror draws: stronger lines, solid glass and full colours for texts.
@MainActor
enum Contrast {
    /// Tests replace it.
    static var isIncreased: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }

    static func follow(_ owner: Any, _ change: Selector) {
        NSWorkspace.shared.notificationCenter.addObserver(
            owner, selector: change, name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }
}
