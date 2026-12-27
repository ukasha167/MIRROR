import AppKit

/// How much Mirror moves and how much glass it draws. Without a choice of the user it does what macOS says under
/// Accessibility.
public enum MotionSettings: String, CaseIterable, Sendable {
    case mac
    /// Always all of it.
    case full

    public static let key = "Motion.look"
    /// Posted after the user chose, so that glass on screen is drawn again.
    public static let didChange = Notification.Name("MirrorMotionSettingsDidChange")

    public static func load(from defaults: UserDefaults = .standard) -> MotionSettings {
        defaults.string(forKey: key).flatMap(MotionSettings.init) ?? .mac
    }

    public func reducesMotion(_ mac: Bool) -> Bool { self == .mac && mac }
    public func reducesTransparency(_ mac: Bool) -> Bool { self == .mac && mac }

    public static var reducesMotion: Bool { load().reducesMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) }
    public static var reducesTransparency: Bool { load().reducesTransparency(NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency) }
}
