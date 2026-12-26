import AppKit

/// From the Mac's keys to the usages of HID page 7, which name a key by its place on a US keyboard.
enum HardKeyMap {
    /// The key at the same place, so that W, A, S and D lie together in a game on every layout. Nil when the
    /// phone, which has the US layout, would type another character there.
    static func usage(typing event: NSEvent) -> UInt8? {
        if let usage = places[event.keyCode] { return usage }
        guard let (usage, plain, shifted) = characters[event.keyCode] else { return nil }
        let flags = event.modifierFlags
        let isShifted = flags.contains(.shift) != (flags.contains(.capsLock) && plain.isLetter)
        return event.characters == String(isShifted ? shifted : plain) ? usage : nil
    }

    /// The key with the same letter, so that Command-A is Control-A on every layout.
    static func usage(forShortcut event: NSEvent) -> UInt8? {
        if let usage = places[event.keyCode] { return usage }
        if let character = event.charactersIgnoringModifiers?.lowercased().first,
           let usage = characters.values.first(where: { $0.plain == character || $0.shifted == character })?.usage { return usage }
        // A layout without Latin letters, such as Urdu.
        return characters[event.keyCode]?.usage
    }

    /// Keys that type the same on every layout, or nothing.
    private static let places: [UInt16: UInt8] = [
        36: 0x28, 76: 0x28, 53: 0x29, 51: 0x2a, 48: 0x2b, 49: 0x2c, // Return, Enter, Escape, Backspace, Tab, space
        122: 0x3a, 120: 0x3b, 99: 0x3c, 118: 0x3d, 96: 0x3e, 97: 0x3f, // F1 to F6
        98: 0x40, 100: 0x41, 101: 0x42, 109: 0x43, 103: 0x44, 111: 0x45, // F7 to F12
        115: 0x4a, 116: 0x4b, 117: 0x4c, 119: 0x4d, 121: 0x4e, // Home, Page Up, forward delete, End, Page Down
        124: 0x4f, 123: 0x50, 125: 0x51, 126: 0x52, // Right, left, down, up
    ]

    /// By the Mac's key code. The number pad is missing: without Num Lock Android takes its digits for arrows.
    private static let characters: [UInt16: (usage: UInt8, plain: Character, shifted: Character)] = {
        let rows: [(UInt8, String, String, [UInt16])] = [
            (0x04, "abcdefghijklmnopqrstuvwxyz", "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
             [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6]),
            (0x1e, "1234567890", "!@#$%^&*()", [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]),
            (0x2d, "-=[]\\", "_+{}|", [27, 24, 33, 30, 42]),
            (0x33, ";'`,./", ":\"~<>?", [41, 39, 50, 43, 47, 44]),
        ]
        var map: [UInt16: (usage: UInt8, plain: Character, shifted: Character)] = [:]
        for (first, plain, shifted, keys) in rows {
            for (index, (key, pair)) in zip(keys, zip(plain, shifted)).enumerated() {
                map[key] = (first + UInt8(index), pair.0, pair.1)
            }
        }
        return map
    }()
}
