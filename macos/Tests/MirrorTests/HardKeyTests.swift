import AppKit
import MirrorLink
import Testing
@testable import MirrorRenderer

@MainActor
struct HardKeyTests {
    private let sent = LinkBox<[TextInput]>([])
    private let old = LinkBox<[Data]>([])
    private let view = MirrorSurfaceView(frame: .zero)

    init() {
        view.onText = { [sent] input in sent.edit { $0.append(input) } }
        view.onControl = { [old] message in old.edit { $0.append(message) } }
        view.received(HardKeyboard(ready: true))
    }

    private func key(_ type: NSEvent.EventType, _ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = [],
                     plain: String? = nil, isARepeat: Bool = false) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: plain ?? characters, isARepeat: isARepeat, keyCode: code))
    }

    private func keys(_ modifiers: UInt8, _ usages: UInt8..., caps: Bool = false) -> TextInput {
        .keys(HardKeys(modifiers: modifiers, capsLock: caps, keys: Data(usages)))
    }

    @Test("Two keys of a game are down together, and each goes up by itself")
    func held() throws {
        view.keyDown(with: try key(.keyDown, "w", 13))
        view.keyDown(with: try key(.keyDown, "d", 2))
        view.keyUp(with: try key(.keyUp, "w", 13))
        view.keyUp(with: try key(.keyUp, "d", 2))
        view.keyUp(with: try key(.keyUp, "d", 2))
        #expect(sent.value == [keys(0, 0x1a), keys(0, 0x1a, 0x07), keys(0, 0x07), keys(0)] && old.value.isEmpty)
    }

    @Test("Shift alone counts, and a repeat says again what is down")
    func shift() throws {
        view.flagsChanged(with: try key(.flagsChanged, "", 56, .shift))
        view.keyDown(with: try key(.keyDown, "W", 13, .shift))
        view.keyDown(with: try key(.keyDown, "W", 13, .shift, isARepeat: true))
        view.flagsChanged(with: try key(.flagsChanged, "", 56))
        #expect(sent.value == [keys(2), keys(2, 0x1a), keys(2, 0x1a), keys(0, 0x1a)])
    }

    @Test("Command is Control, and its key goes up at once, because macOS reports no release")
    func command() throws {
        view.flagsChanged(with: try key(.flagsChanged, "", 55, .command))
        view.keyDown(with: try key(.keyDown, "z", 6, .command))
        view.keyDown(with: try key(.keyDown, "z", 6, [.command, .shift]))
        view.flagsChanged(with: try key(.flagsChanged, "", 55))
        #expect(sent.value == [keys(1, 0x1d), keys(0), keys(3, 0x1d), keys(2), keys(0)] && old.value.isEmpty)
    }

    @Test("A shortcut goes by its letter, and by its place on a layout without Latin letters")
    func layouts() throws {
        // Command-A on a French keyboard, where A lies at Q. Then Control-C on an Urdu one.
        view.keyDown(with: try key(.keyDown, "a", 12, .command))
        view.keyDown(with: try key(.keyDown, "\u{3}", 8, .control, plain: "چ"))
        #expect(sent.value == [keys(1, 0x04), keys(0), keys(1, 0x06)])
    }

    @Test("What the phone's US layout cannot type goes as text")
    func text() throws {
        view.keyDown(with: try key(.keyDown, "z", 13))
        view.keyDown(with: try key(.keyDown, "å", 0, .option, plain: "a"))
        view.keyDown(with: try key(.keyDown, "5", 87, .numericPad))
        #expect(sent.value.isEmpty && old.value == ["z", "å", "5"].map(ScrcpyControlEncoder.injectText))
    }

    @Test("Caps Lock goes along with a letter")
    func capsLock() throws {
        view.keyDown(with: try key(.keyDown, "A", 0, .capsLock))
        view.keyDown(with: try key(.keyDown, "1", 18, .capsLock))
        #expect(sent.value == [keys(0, 0x04, caps: true), keys(0, 0x04, 0x1e, caps: true)])
    }

    @Test("A seventh key waits for room")
    func many() throws {
        for (letter, code) in [("a", 0), ("s", 1), ("d", 2), ("f", 3), ("h", 4), ("g", 5), ("z", 6)] as [(String, UInt16)] {
            view.keyDown(with: try key(.keyDown, letter, code))
        }
        #expect(sent.value.count == 6)
        view.keyUp(with: try key(.keyUp, "z", 6))
        #expect(sent.value.count == 6)
    }

    @Test("All keys go up when the view loses the keyboard")
    func focus() throws {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.makeFirstResponder(view)
        view.keyDown(with: try key(.keyDown, "w", 13))
        window.makeFirstResponder(nil)
        #expect(sent.value == [keys(0, 0x1a), keys(0)])
    }

    @Test("A key that opened a text field goes up, and Shift belongs to the field's input method")
    func field() throws {
        view.keyDown(with: try key(.keyDown, "/", 44))
        view.received(TextField(field: 1, kind: .text, sequence: 0, text: "", selectionStart: 0, selectionEnd: 0, marked: false))
        view.keyUp(with: try key(.keyUp, "/", 44))
        view.flagsChanged(with: try key(.flagsChanged, "", 56, .shift))
        #expect(sent.value == [keys(0, 0x38), keys(0)])
    }

    @Test("A new session gets key codes and text until its keyboard is there")
    func newSession() throws {
        view.forgetText()
        view.flagsChanged(with: try key(.flagsChanged, "", 56, .shift))
        view.keyDown(with: try key(.keyDown, "w", 13))
        #expect(sent.value.isEmpty && old.value == [ScrcpyControlEncoder.injectText("w")])
    }
}
