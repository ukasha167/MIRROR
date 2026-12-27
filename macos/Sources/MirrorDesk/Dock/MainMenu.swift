import AppKit

/// A menu command that knows by itself whether it can run and whether it is ticked.
final class CommandItem: NSMenuItem, NSMenuItemValidation {
    private let run: () -> Void
    private let isPossible: () -> Bool
    private let isOn: () -> Bool

    init(_ title: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command,
         if isPossible: @escaping () -> Bool = { true }, isOn: @escaping () -> Bool = { false }, run: @escaping () -> Void) {
        (self.run, self.isPossible, self.isOn) = (run, isPossible, isOn)
        super.init(title: title, action: #selector(choose), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func choose() { run() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        state = isOn() ? .on : .off
        return isPossible()
    }
}

/// The main menu. Its keys are iPhone Mirroring's where both have the command.
@MainActor
enum MainMenu {
    static func make(for dock: DockController) -> NSMenu {
        let menu = NSMenu()
        let window = submenu("Window", in: windowItems(dock))
        for each in [submenu("Mirror", in: appItems(dock)), submenu("Edit", in: editItems()), submenu("Phone", in: phoneItems(dock)), submenu("View", in: viewItems(dock)),
                     window, submenu("Help", in: helpItems(dock))] { menu.addItem(each) }
        NSApp?.windowsMenu = window.submenu
        return menu
    }

    private static func submenu(_ title: String, in items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    /// AppKit's own commands find their target by themselves.
    private static func standard(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    private static func appItems(_ dock: DockController) -> [NSMenuItem] {
        [
            standard("About Mirror", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            CommandItem("Settings...", ",") { [weak dock] in dock?.showSettings() },
            .separator(),
            CommandItem("Sync Clipboard", isOn: { [weak dock] in dock?.desk.clipboardEnabled ?? false }) { [weak dock] in dock?.desk.clipboardEnabled.toggle() },
            CommandItem("Show Received Files") { [weak dock] in dock?.showReceivedFiles() },
            .separator(),
            standard("Hide Mirror", #selector(NSApplication.hide(_:)), "h"),
            standard("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            standard("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            standard("Quit Mirror", #selector(NSApplication.terminate(_:)), "q"),
        ]
    }

    /// Command-C and the like are not here: the phone's text field gets those keys itself.
    private static func editItems() -> [NSMenuItem] {
        let emoji = #selector(NSApplication.orderFrontCharacterPalette(_:))
        // The shortcut that newer keyboards have on them.
        let globe = standard("Emoji & Symbols", emoji, "e", .function)
        globe.isHidden = true
        globe.allowsKeyEquivalentWhenHidden = true
        return [standard("Emoji & Symbols", emoji, " ", [.control, .command]), globe]
    }

    private static func phoneItems(_ dock: DockController) -> [NSMenuItem] {
        let hasPicture = { [weak dock] in dock?.hasPicture ?? false }
        func button(_ title: String, _ key: String, _ button: NavigationButtons.Button) -> NSMenuItem {
            CommandItem(title, key, if: hasPicture) { [weak dock] in dock?.perform(.button(button)) }
        }
        return [
            button("Home", "1", .home), button("App Switcher", "2", .recents),
            CommandItem("Search", "3", if: hasPicture) { [weak dock] in dock?.perform(.search) },
            button("Recent Files", "4", .shelf),
            button("Back", "[", .back),
            CommandItem("Send Files...", "o", if: hasPicture) { [weak dock] in dock?.chooseFiles() },
            CommandItem("Open App on Phone", if: { [weak dock] in dock?.window?.canOpenOnPhone ?? false }) { [weak dock] in dock?.window?.openFrontOnPhone() },
            .separator(),
            CommandItem("Connect Again", "r", if: { [weak dock] in !(dock?.hasPicture ?? true) }) { [weak dock] in dock?.tryAgain() },
            CommandItem("Use Wi-Fi on This Network", if: { [weak dock] in dock?.desk.canApproveNetwork ?? false }) { [weak dock] in dock?.desk.approveNetwork() },
            CommandItem("Pair This Phone", if: { [weak dock] in dock?.canPair ?? false }) { [weak dock] in dock?.pair() },
            CommandItem("Forget This Phone...", if: { [weak dock] in dock?.hasPhone ?? false }) { [weak dock] in dock?.askToForget() },
        ]
    }

    private static func viewItems(_ dock: DockController) -> [NSMenuItem] {
        let hasWindow = { [weak dock] in dock?.window != nil }
        func size(_ title: String, _ key: String, _ shortcut: WindowShortcut) -> NSMenuItem {
            CommandItem(title, key, if: hasWindow) { [weak dock] in dock?.perform(shortcut) }
        }
        // On many keyboards plus is Shift and the key of "=".
        let larger = size("Larger", "=", .larger)
        larger.isHidden = true
        larger.allowsKeyEquivalentWhenHidden = true
        return [
            CommandItem("Always Show Toolbar", isOn: { [weak dock] in dock?.keepsToolbar ?? false }) { [weak dock] in dock?.keepsToolbar.toggle() },
            size("Use Toolbar with the Keyboard", "t", .toolbar).with([.command, .option]),
            .separator(),
            size("Larger", "+", .larger), larger, size("Smaller", "-", .smaller),
            size("Default Size", "0", .defaultSize), size("Phone's Shape", "9", .phoneSize),
            .separator(),
            size("Enter or Leave Full Screen", "f", .fullScreen).with([.command, .control]),
        ]
    }

    private static func windowItems(_ dock: DockController) -> [NSMenuItem] {
        [
            CommandItem("Show Phone", "n") { [weak dock] in dock?.showWindow() },
            standard("Close", #selector(NSWindow.performClose(_:)), "w"),
            standard("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            standard("Zoom", #selector(NSWindow.performZoom(_:))),
            .separator(),
            standard("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
        ]
    }

    private static func helpItems(_ dock: DockController) -> [NSMenuItem] {
        [
            CommandItem("Turn On USB Debugging") { [weak dock] in dock?.explain(.charging) },
            CommandItem("The Phone Is Not Found on Wi-Fi") { [weak dock] in dock?.explain(.networks) },
            .separator(),
            CommandItem("Copy Details for a Bug Report") { [weak dock] in dock?.copyDetails() },
            submenu("Debug Windows", in: debugItems(dock)),
        ]
    }

    /// The windows from before the Dock app.
    private static func debugItems(_ dock: DockController) -> [NSMenuItem] {
        func window(_ title: String, _ kind: DeskController.WindowKind) -> NSMenuItem {
            CommandItem(title, if: { [weak dock] in dock?.desk.canToggle(kind) ?? false },
                        isOn: { [weak dock] in dock?.desk.openWindows.contains(kind) ?? false }) { [weak dock] in dock?.desk.toggle(kind) }
        }
        return [window("Desk Mode", .desk), window("The Phone's Own Screen, Turned Off", .panelOff)]
    }
}

private extension NSMenuItem {
    func with(_ modifiers: NSEvent.ModifierFlags) -> NSMenuItem {
        keyEquivalentModifierMask = modifiers
        return self
    }
}
