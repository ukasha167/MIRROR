import AppKit

/// A key on the phone that does what one of macOS's editing commands does, such as "one word to the left". macOS
/// makes the command from the keys, with the user's own key bindings.
struct TextCommand: Equatable {
    typealias Key = ScrcpyControlEncoder.AndroidKeyCode

    static let shift: Int32 = 0x1
    static let alt: Int32 = 0x2
    static let control: Int32 = 0x1000

    let key: Int32
    var modifiers: Int32 = 0

    /// Nil for a command that the phone has no key for.
    init?(_ selector: Selector) {
        let extends = "AndModifySelection:"
        var name = NSStringFromSelector(selector)
        let isExtending = name.hasSuffix(extends)
        if isExtending { name = name.dropLast(extends.count) + ":" }
        guard let (key, modifiers) = Self.commands[name] else { return nil }
        self.key = key.rawValue
        self.modifiers = modifiers | (isExtending ? Self.shift : 0)
    }

    /// Command with a letter or digit is Control on Android: Cmd-C, Cmd-A, Cmd-Z, Shift-Cmd-Z.
    init?(command event: NSEvent) {
        guard let characters = event.charactersIgnoringModifiers?.lowercased(), let scalar = characters.unicodeScalars.first,
              scalar.isASCII, scalar.properties.isAlphabetic || ("0"..."9").contains(scalar),
              let key = ScrcpyControlEncoder.androidKeyCode(macKeyCode: event.keyCode, charactersIgnoringModifiers: characters)
        else { return nil }
        self.key = key
        modifiers = Self.control | (event.modifierFlags.contains(.shift) ? Self.shift : 0)
    }

    private static let commands: [String: (Key, Int32)] = [
        "moveLeft:": (.dpadLeft, 0), "moveBackward:": (.dpadLeft, 0),
        "moveRight:": (.dpadRight, 0), "moveForward:": (.dpadRight, 0),
        "moveUp:": (.dpadUp, 0), "moveDown:": (.dpadDown, 0),
        "moveWordLeft:": (.dpadLeft, control), "moveWordBackward:": (.dpadLeft, control),
        "moveWordRight:": (.dpadRight, control), "moveWordForward:": (.dpadRight, control),
        "moveToBeginningOfLine:": (.moveHome, 0), "moveToLeftEndOfLine:": (.moveHome, 0),
        "moveToBeginningOfParagraph:": (.moveHome, 0),
        "moveToEndOfLine:": (.moveEnd, 0), "moveToRightEndOfLine:": (.moveEnd, 0), "moveToEndOfParagraph:": (.moveEnd, 0),
        "moveToBeginningOfDocument:": (.moveHome, control), "scrollToBeginningOfDocument:": (.moveHome, control),
        "moveToEndOfDocument:": (.moveEnd, control), "scrollToEndOfDocument:": (.moveEnd, control),
        "pageUp:": (.pageUp, 0), "scrollPageUp:": (.pageUp, 0), "pageDown:": (.pageDown, 0), "scrollPageDown:": (.pageDown, 0),
        "deleteBackward:": (.del, 0), "deleteForward:": (.forwardDel, 0),
        "deleteWordBackward:": (.del, control), "deleteWordForward:": (.forwardDel, control),
        "deleteToBeginningOfLine:": (.del, alt), "deleteToEndOfLine:": (.forwardDel, alt), "deleteToEndOfParagraph:": (.forwardDel, alt),
        "insertNewline:": (.enter, 0), "insertLineBreak:": (.enter, shift), "insertNewlineIgnoringFieldEditor:": (.enter, shift),
        "insertTab:": (.tab, 0), "insertBacktab:": (.tab, shift),
    ]
}
