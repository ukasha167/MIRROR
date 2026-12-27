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
        let window = submenu(words("Window"), in: windowItems(dock))
        for each in [submenu("Mirror", in: appItems(dock)), submenu(words("Edit"), in: editItems()), submenu(words("Phone"), in: phoneItems(dock)), submenu(words("View"), in: viewItems(dock)),
                     window, submenu(words("Help"), in: helpItems(dock))] { menu.addItem(each) }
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
            standard(words("About Mirror"), #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            CommandItem(words("Settings..."), ",") { [weak dock] in dock?.showSettings() },
            .separator(),
            CommandItem(words("Sync Clipboard"), isOn: { [weak dock] in dock?.desk.clipboardEnabled ?? false }) { [weak dock] in dock?.desk.clipboardEnabled.toggle() },
            CommandItem(words("Show Received Files")) { [weak dock] in dock?.showReceivedFiles() },
            .separator(),
            standard(words("Hide Mirror"), #selector(NSApplication.hide(_:)), "h"),
            standard(words("Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            standard(words("Show All"), #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            standard(words("Quit Mirror"), #selector(NSApplication.terminate(_:)), "q"),
        ]
    }

    /// Command-C and the like are not here: the phone's text field gets those keys itself.
    private static func editItems() -> [NSMenuItem] {
        let emoji = #selector(NSApplication.orderFrontCharacterPalette(_:))
        // The shortcut that newer keyboards have on them.
        let globe = standard(words("Emoji & Symbols"), emoji, "e", .function)
        globe.isHidden = true
        globe.allowsKeyEquivalentWhenHidden = true
        return [standard(words("Emoji & Symbols"), emoji, " ", [.control, .command]), globe]
    }

    private static func phoneItems(_ dock: DockController) -> [NSMenuItem] {
        let hasPicture = { [weak dock] in dock?.hasPicture ?? false }
        func button(_ title: String, _ key: String, _ button: NavigationButtons.Button) -> NSMenuItem {
            CommandItem(title, key, if: hasPicture) { [weak dock] in dock?.perform(.button(button)) }
        }
        return [
            button(words("Home"), "1", .home), button(words("App Switcher"), "2", .recents),
            CommandItem(words("Search"), "3", if: hasPicture) { [weak dock] in dock?.perform(.search) },
            button(words("Quick Settings"), "4", .quickSettings),
            button(words("Recent Files"), "5", .shelf),
            button(words("Back"), "[", .back),
            CommandItem(words("Send Files..."), "o", if: hasPicture) { [weak dock] in dock?.chooseFiles() },
            CommandItem(words("Open App on Phone"), if: { [weak dock] in dock?.window?.canOpenOnPhone ?? false }) { [weak dock] in dock?.window?.openFrontOnPhone() },
            .separator(),
            CommandItem(words("Connect Again"), "r", if: { [weak dock] in !(dock?.hasPicture ?? true) }) { [weak dock] in dock?.tryAgain() },
            CommandItem(words("Use Wi-Fi on This Network"), if: { [weak dock] in dock?.desk.canApproveNetwork ?? false }) { [weak dock] in dock?.desk.approveNetwork() },
            CommandItem(words("Pair This Phone"), if: { [weak dock] in dock?.canPair ?? false }) { [weak dock] in dock?.pair() },
            CommandItem(words("Forget This Phone..."), if: { [weak dock] in dock?.hasPhone ?? false }) { [weak dock] in dock?.askToForget() },
        ]
    }

    private static func viewItems(_ dock: DockController) -> [NSMenuItem] {
        let hasWindow = { [weak dock] in dock?.window != nil }
        func size(_ title: String, _ key: String, _ shortcut: WindowShortcut) -> NSMenuItem {
            CommandItem(title, key, if: hasWindow) { [weak dock] in dock?.perform(shortcut) }
        }
        // On many keyboards plus is Shift and the key of "=".
        let larger = size(words("Larger"), "=", .larger)
        larger.isHidden = true
        larger.allowsKeyEquivalentWhenHidden = true
        return [
            CommandItem(words("Always Show Toolbar"), isOn: { [weak dock] in dock?.keepsToolbar ?? false }) { [weak dock] in dock?.keepsToolbar.toggle() },
            size(words("Use Toolbar with the Keyboard"), "t", .toolbar).with([.command, .option]),
            .separator(),
            size(words("Larger"), "+", .larger), larger, size(words("Smaller"), "-", .smaller),
            size(words("Default Size"), "0", .defaultSize), size(words("Phone's Shape"), "9", .phoneSize),
            .separator(),
            size(words("Enter or Leave Full Screen"), "f", .fullScreen).with([.command, .control]),
        ]
    }

    private static func windowItems(_ dock: DockController) -> [NSMenuItem] {
        [
            CommandItem(words("Show Phone"), "n") { [weak dock] in dock?.showWindow() },
            standard(words("Close"), #selector(NSWindow.performClose(_:)), "w"),
            standard(words("Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"),
            standard(words("Zoom"), #selector(NSWindow.performZoom(_:))),
            .separator(),
            standard(words("Bring All to Front"), #selector(NSApplication.arrangeInFront(_:))),
        ]
    }

    private static func helpItems(_ dock: DockController) -> [NSMenuItem] {
        [
            CommandItem(words("Turn On USB Debugging")) { [weak dock] in dock?.explain(.charging) },
            CommandItem(words("The Phone Is Not Found on Wi-Fi")) { [weak dock] in dock?.explain(.networks) },
            .separator(),
            CommandItem(words("Copy Details for a Bug Report")) { [weak dock] in dock?.copyDetails() },
            submenu(words("Debug Windows"), in: debugItems(dock)),
        ]
    }

    /// The windows from before the Dock app.
    private static func debugItems(_ dock: DockController) -> [NSMenuItem] {
        func window(_ title: String, _ kind: DeskController.WindowKind) -> NSMenuItem {
            CommandItem(title, if: { [weak dock] in dock?.desk.canToggle(kind) ?? false },
                        isOn: { [weak dock] in dock?.desk.openWindows.contains(kind) ?? false }) { [weak dock] in dock?.desk.toggle(kind) }
        }
        return [window(words("Desk Mode"), .desk), window(words("The Phone's Own Screen, Turned Off"), .panelOff)]
    }
}

private extension NSMenuItem {
    func with(_ modifiers: NSEvent.ModifierFlags) -> NSMenuItem {
        keyEquivalentModifierMask = modifiers
        return self
    }
}
