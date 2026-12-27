import AppKit

/// What the keys do in a phone window. The debug windows read them themselves: the menu bar app has no main
/// menu that the user sees. In the Dock app the main menu has the same commands (`MainMenu`).
enum WindowShortcut: Equatable {
    case button(NavigationButtons.Button)
    /// The app list with its search field.
    case search
    case larger, smaller, defaultSize
    /// The phone's own shape, whatever the window shows now.
    case phoneSize
    case close, minimize, fullScreen
    /// Shows the toolbar and gives it the keyboard.
    case toolbar

    /// Nil: the key is not the window's. `buttons` are the ones this window has.
    init?(_ event: NSEvent, buttons: [NavigationButtons.Button]) {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return nil }
        switch (modifiers, key) {
        case ([.command, .option], "t"): self = .toolbar
        case ([.command, .control], "f"): self = .fullScreen
        // On many keyboards plus is Shift and the key of "=".
        case ([.command], "+"), ([.command], "="), ([.command, .shift], "+"): self = .larger
        case ([.command], "-"): self = .smaller
        case ([.command], "w"): self = .close
        case ([.command], "m"): self = .minimize
        case ([.command], _):
            // French keyboards give a digit only with Shift, so its place on the keyboard counts too.
            let digit = [18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 25: "9", 29: "0"][Int(event.keyCode)] ?? key
            if digit == "0" {
                self = .defaultSize
            } else if digit == "9" {
                self = .phoneSize
            } else if digit == "3" {
                self = .search
            } else if let button = buttons.first(where: { $0.key == key || $0.digit == digit }) {
                self = .button(button)
            } else {
                return nil
            }
        default: return nil
        }
    }

    /// Whether a key that stays down does it again and again.
    var repeats: Bool {
        switch self {
        case .larger, .smaller, .button(.back): true
        default: false
        }
    }
}
