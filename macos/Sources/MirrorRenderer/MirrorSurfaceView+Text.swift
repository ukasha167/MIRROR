import AppKit
import MirrorLink

/// Typing with every input method of the Mac: dead keys, the accents of a held key, emoji, dictation, and
/// methods with candidates such as Pinyin. macOS works on `phoneText`, and each change goes to Mirror Keyboard on
/// the phone. Keys that edit go the same way, so that a letter and a Backspace cannot overtake each other.
///
/// Without a text field the keys go to the app one by one: see MirrorSurfaceView+Keys.swift.
extension MirrorSurfaceView {
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    public func received(_ field: TextField) {
        defer { protectTyping() }
        let wasActive = phoneText.isActive
        // The context is gone once the field is.
        let context = inputContext
        if phoneText.received(field, now: now) { context?.discardMarkedText() }
        if wasActive != phoneText.isActive, window?.firstResponder === self { context?.invalidateCharacterCoordinates() }
    }

    public func received(_ caret: TextCaret) {
        phoneText.received(caret)
        if phoneText.marked != nil { inputContext?.invalidateCharacterCoordinates() }
    }

    /// Another session starts.
    public func forgetText() {
        if phoneText.marked != nil { inputContext?.discardMarkedText() }
        phoneText = PhoneText()
        hardKeys = HardKeyState()
        protectTyping()
    }

    /// No other program on the Mac may read a password on its way to the phone. Only while this view gets the keys:
    /// secure input counts for the whole Mac, and shortcuts of other programs stop working with it.
    @objc func protectTyping() {
        secureInput.set(phoneText.kind == .password && hasFocus && window?.isKeyWindow == true)
    }

    /// A click or another view ends the marked text and keeps its letters.
    func endMark() {
        guard phoneText.marked != nil else { return }
        inputContext?.discardMarkedText()
        unmarkText()
    }

    func type(_ event: NSEvent) {
        if event.modifierFlags.contains(.command), let command = TextCommand(command: event) { return press(command) }
        typedKey = event
        interpretKeyEvents([event])
        typedKey = nil
    }

    private func press(_ command: TextCommand) {
        onText?(.press(phoneText.press(command.key, modifiers: command.modifiers, now: now)))
    }

    private func send(_ edit: EditText) { onText?(.edit(edit)) }

    /// In screen coordinates. An app that does not tell its caret gets the bottom of the picture.
    var caretOnScreen: NSRect {
        let picture = videoRect
        var rect = NSRect(x: picture.minX, y: picture.maxY - 20, width: 0, height: 20)
        if let caret = phoneText.caret, videoSize.width > 0, videoSize.height > 0 {
            let across = picture.width / videoSize.width, down = picture.height / videoSize.height
            let top = min(caret.top, caret.bottom), bottom = max(caret.top, caret.bottom)
            rect = NSRect(x: picture.minX + CGFloat(caret.x) * across, y: picture.minY + CGFloat(top) * down,
                          width: 0, height: CGFloat(bottom - top) * down)
        }
        let inWindow = convert(rect, to: nil)
        return window?.convertToScreen(inWindow) ?? inWindow
    }
}

extension MirrorSurfaceView: @preconcurrency NSTextInputClient {
    private static func plain(_ string: Any) -> String {
        (string as? NSAttributedString)?.string ?? string as? String ?? ""
    }

    public func insertText(_ string: Any, replacementRange: NSRange) {
        let text = Self.plain(string)
        guard phoneText.isActive, !text.isEmpty || phoneText.marked != nil || replacementRange.location != NSNotFound else { return }
        phoneText.insert(text, replacing: replacementRange, now: now).forEach(send)
    }

    public func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let text = Self.plain(string)
        guard phoneText.isActive, !text.isEmpty || phoneText.marked != nil else { return }
        send(phoneText.mark(text, inside: selectedRange, replacing: replacementRange, now: now))
    }

    public func unmarkText() {
        if let edit = phoneText.unmark(now: now) { send(edit) }
    }

    public override func doCommand(by selector: Selector) {
        // Android turns Escape into Back only when it comes as a key of its own.
        if selector == #selector(cancelOperation(_:)) {
            ScrcpyControlEncoder.tapKeycode(ScrcpyControlEncoder.AndroidKeyCode.escape.rawValue).forEach { onControl?($0) }
            return
        }
        guard var command = TextCommand(selector) else { return }
        // Chats on the web tell Return from Shift-Return, which macOS gives the same command.
        if command.key == TextCommand.Key.enter.rawValue, typedKey?.modifierFlags.contains(.shift) == true {
            command.modifiers |= TextCommand.shift
        }
        press(command)
    }

    /// Command-V with text in a field. The keyboard types it, because Android keeps its clipboard from every app while
    /// the phone is locked. So the text comes without its style.
    func pasteAsText() -> Bool {
        guard phoneText.isActive, pasteboard.availableType(from: [.fileURL]) == nil,
              let text = pasteboard.string(forType: .string), !text.isEmpty, text.utf8.count <= Self.longestPaste else { return false }
        insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        return true
    }

    private static let longestPaste = 100_000

    public func hasMarkedText() -> Bool { phoneText.marked != nil }
    public func markedRange() -> NSRange { phoneText.marked ?? NSRange(location: NSNotFound, length: 0) }
    public func selectedRange() -> NSRange { phoneText.isActive ? phoneText.selection : NSRange(location: NSNotFound, length: 0) }
    public func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    public func characterIndex(for point: NSPoint) -> Int { NSNotFound }

    public func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        let part = NSIntersectionRange(range, NSRange(location: 0, length: phoneText.text.length))
        guard part.length > 0 else { return nil }
        actualRange?.pointee = part
        return NSAttributedString(string: phoneText.text.substring(with: part))
    }

    public func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        actualRange?.pointee = range
        return caretOnScreen
    }
}
