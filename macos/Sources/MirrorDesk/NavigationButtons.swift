/// Android navigation as buttons in the window's toolbar. Android hides its own taskbar
/// while the phone is locked, so desk mode depends on these.
///
/// Shortcuts follow scrcpy's (Cmd in place of scrcpy's Alt): Cmd+B, Cmd+H, Cmd+S, Cmd+N.
/// Cmd+K opens the Apps menu. Home and App switcher also have iPhone Mirroring's Cmd+1 and Cmd+2.
/// `WindowShortcut` reads the keys. Home and App switcher also have its symbols.
enum NavigationButtons {
    enum Button: CaseIterable {
        case back, home, recents, quickSettings, shelf, notifications, apps

        var symbol: String {
            switch self {
            case .back: "arrowtriangle.backward"
            case .home: "square.grid.3x3"
            case .recents: "square.stack"
            case .quickSettings: "switch.2"
            case .shelf: "photo.on.rectangle"
            case .notifications: "bell"
            case .apps: "magnifyingglass"
            }
        }

        var label: String {
            switch self {
            case .back: words("Back")
            case .home: words("Home")
            case .recents: words("App switcher")
            case .quickSettings: words("Quick settings")
            case .shelf: words("Recent files")
            case .notifications: words("Notifications")
            case .apps: words("Open an app")
            }
        }

        var key: String {
            switch self {
            case .back: "b"
            case .home: "h"
            case .recents: "s"
            case .quickSettings: "4"
            case .shelf: "r"
            case .notifications: "n"
            case .apps: "k"
            }
        }

        /// iPhone Mirroring's key for the same thing.
        var digit: String? {
            switch self {
            case .home: "1"
            case .recents: "2"
            case .quickSettings: "4"
            case .shelf: "5"
            case .back, .notifications, .apps: nil
            }
        }

        var help: String { "\(label) (⌘\(digit ?? key.uppercased()))" }

        /// Desk mode: the notification shade exists only on the phone's own screen. Recents
        /// opens a Mac-drawn Overview (Android has none on a virtual display); Apps opens the
        /// Mac-drawn launcher.
        ///
        /// Quick settings belong after `recents`, once they exist. Only the Dock app has the shelf.
        static func forMode(desk: Bool) -> [Button] {
            desk ? [.back, .home, .recents, .apps] : [.back, .home, .recents, .notifications]
        }
    }

    /// What a button does in desk mode, where the phone's own Home and Recents do not work.
    enum DeskAction { case ignore, home, launcher, overview, sendKey }

    static func deskAction(_ button: Button, soloApp: Bool) -> DeskAction {
        switch button {
        case .home where soloApp, .apps where soloApp: .ignore
        case .home: .home
        case .apps: .launcher
        case .recents where !soloApp: .overview
        default: .sendKey
        }
    }
}
