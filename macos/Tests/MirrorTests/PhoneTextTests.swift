import AppKit
import MirrorLink
import Testing
@testable import MirrorRenderer

@MainActor
struct PhoneTextTests {
    private let sent = LinkBox<[TextInput]>([])
    private let keys = LinkBox<[Data]>([])
    private let view = MirrorSurfaceView(frame: CGRect(x: 0, y: 0, width: 100, height: 200))
    private let nowhere = NSRange(location: NSNotFound, length: 0)

    init() {
        view.onText = { [sent] input in sent.edit { $0.append(input) } }
        view.onControl = { [keys] message in keys.edit { $0.append(message) } }
    }

    private func field(_ text: String, _ start: Int, _ end: Int? = nil, number: UInt32 = 1, sequence: UInt32 = 0,
                       kind: TextKind = .text, marked: Bool = false) -> TextField {
        TextField(field: number, kind: kind, sequence: sequence, text: text, selectionStart: UInt16(start),
                  selectionEnd: UInt16(end ?? start), marked: marked)
    }

    private func edit(_ sequence: UInt32, _ action: TextAction, _ text: String, before: UInt16 = 0, length: UInt16 = 0,
                      caret: UInt16? = nil) -> TextInput {
        .edit(EditText(sequence: sequence, action: action, before: before, length: length, text: text,
                       caret: caret ?? UInt16(text.utf16.count)))
    }

    private var content: String { view.phoneText.text as String }

    @Test("Without a text field nothing is typed into one, and no input method takes the keys")
    func inactive() {
        #expect(view.inputContext == nil)
        view.insertText("a", replacementRange: nowhere)
        #expect(sent.value.isEmpty && view.selectedRange().location == NSNotFound)
        view.received(field("", 0))
        #expect(view.inputContext != nil)
        view.received(field("", 0, number: 0, kind: .none))
        #expect(view.inputContext == nil)
    }

    @Test("Urdu, emoji and accents arrive as they are", arguments: ["سلام", "👨‍👩‍👧", "é"])
    func insert(text: String) {
        view.received(field("ab", 1))
        view.insertText(text, replacementRange: nowhere)
        #expect(sent.value == [edit(1, .insert, text)])
        #expect(content == "a\(text)b" && view.selectedRange() == NSRange(location: 1 + text.utf16.count, length: 0))
    }

    @Test("The accent of a held key replaces its letter")
    func accent() {
        view.received(field("caf", 3))
        view.insertText("e", replacementRange: nowhere)
        view.insertText("é", replacementRange: NSRange(location: 3, length: 1))
        #expect(sent.value.last == edit(2, .insert, "é", before: 1, length: 1))
        #expect(content == "café" && view.selectedRange().location == 4)
    }

    @Test("A word further left is replaced, and the caret keeps its place in the text")
    func replaceLeft() {
        view.received(field("teh cat", 7))
        view.insertText("them", replacementRange: NSRange(location: 0, length: 3))
        #expect(sent.value == [edit(1, .insert, "them", before: 7, length: 3)])
        #expect(content == "them cat" && view.selectedRange().location == 8)
    }

    @Test("Pinyin is marked, changes, and becomes characters")
    func marked() {
        view.received(field("x", 1))
        view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: nowhere)
        view.setMarkedText("nihao", selectedRange: NSRange(location: 2, length: 0), replacementRange: nowhere)
        #expect(view.markedRange() == NSRange(location: 1, length: 5) && view.selectedRange().location == 3)
        view.insertText("你好", replacementRange: nowhere)
        #expect(sent.value == [edit(1, .mark, "ni"), edit(2, .mark, "nihao", caret: 2), edit(3, .insert, "你好")])
        #expect(content == "x你好" && !view.hasMarkedText())
    }

    @Test("Marked text that the user deletes leaves nothing, and a second unmark sends nothing")
    func unmark() {
        view.received(field("", 0))
        view.setMarkedText("n", selectedRange: NSRange(location: 1, length: 0), replacementRange: nowhere)
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: nowhere)
        #expect(!view.hasMarkedText() && content.isEmpty)
        view.unmarkText()
        #expect(sent.value.count == 2)
    }

    @Test("An answer from before the last key does not take that key back. A silent phone is believed later")
    func late() {
        var text = PhoneText()
        _ = text.received(field("", 0), now: 0)
        _ = text.insert("a", replacing: nowhere, now: 1)
        _ = text.insert("b", replacing: nowhere, now: 1)
        _ = text.received(field("a", 1, sequence: 1), now: 1.1)
        #expect(text.text as String == "ab")
        _ = text.received(field("ab!", 3, sequence: 2), now: 1.2)
        #expect(text.text as String == "ab!")
        _ = text.insert("c", replacing: nowhere, now: 2)
        _ = text.received(field("ab!", 1, sequence: 2), now: 4)
        #expect(text.text as String == "ab!" && text.selection.location == 1)
    }

    @Test("The app or another field ends the marked text")
    func markEnds() {
        var text = PhoneText()
        let whole = NSRange(location: 2, length: 0)
        var isOver = text.received(field("", 0), now: 0)
        #expect(!isOver)
        _ = text.mark("ni", inside: whole, replacing: nowhere, now: 1)
        isOver = text.received(field("ni", 2, sequence: 1, marked: true), now: 1)
        #expect(!isOver && text.marked != nil)
        isOver = text.received(field("ni", 0, sequence: 1), now: 1)
        #expect(isOver && text.marked == nil)
        _ = text.mark("ni", inside: whole, replacing: nowhere, now: 2)
        isOver = text.received(field("", 0, number: 2, sequence: 1), now: 2)
        #expect(isOver && text.marked == nil)
    }

    @Test("Wrong numbers from an app stay inside the text")
    func hostile() {
        view.received(field("ab", 60_000, 3))
        #expect(view.selectedRange() == NSRange(location: 2, length: 0))
        view.insertText("c", replacementRange: NSRange(location: 90, length: 9))
        #expect(content == "abc")
    }

    @Test("A long dictation goes out in parts, in order, and no character is cut")
    func long() {
        let all = String(repeating: "👨‍👩‍👧a", count: 1_500)
        let parts = PhoneText.parts(all)
        #expect(parts.count > 1 && parts.joined() == all && parts.allSatisfy { $0.utf16.count <= PhoneText.longestPart })
        #expect(parts.reduce(0) { $0 + $1.count } == all.count)
    }

    @Test("macOS's editing commands become Android's keys", arguments: [
        ("deleteBackward:", 67, 0), ("moveWordLeft:", 21, 0x1000), ("moveWordLeftAndModifySelection:", 21, 0x1001),
        ("moveToBeginningOfLine:", 122, 0), ("deleteToBeginningOfLine:", 67, 2), ("insertBacktab:", 61, 1),
    ] as [(String, UInt16, UInt32)])
    func commands(name: String, key: UInt16, modifiers: UInt32) {
        view.received(field("", 0))
        view.doCommand(by: NSSelectorFromString(name))
        #expect(sent.value == [.press(PressKey(sequence: 1, key: key, modifiers: modifiers))] && keys.value.isEmpty)
    }

    private func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    @Test("In a text field Command is Control, and Escape stays a key of its own")
    func command() throws {
        view.received(field("", 0))
        view.keyDown(with: try key("c", 8, .command))
        view.keyDown(with: try key("z", 6, [.command, .shift]))
        #expect(sent.value == [.press(PressKey(sequence: 1, key: 31, modifiers: 0x1000)),
                               .press(PressKey(sequence: 2, key: 54, modifiers: 0x1001))])
        view.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(keys.value == ScrcpyControlEncoder.tapKeycode(111))
    }

    @Test("Candidates open at the caret, which belongs to the field")
    func caret() {
        view.videoSize = CGSize(width: 1000, height: 2000)
        view.received(field("", 0))
        view.received(TextCaret(field: 9, x: 1, top: 1, bottom: 2))
        #expect(view.phoneText.caret == nil)
        view.received(TextCaret(field: 1, x: 500, top: 400, bottom: 500))
        // The view stands on its head without a window, so only the size and the side count here.
        #expect(view.caretOnScreen.minX == 50 && view.caretOnScreen.height == 10)
    }

    @Test("A password has no text on the Mac, and typing works")
    func password() {
        view.received(field("", 0, kind: .password))
        view.insertText("x", replacementRange: nowhere)
        #expect(sent.value == [edit(1, .insert, "x")])
    }
}
