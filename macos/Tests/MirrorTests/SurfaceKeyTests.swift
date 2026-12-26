import AppKit
import Testing
@testable import MirrorLink
@testable import MirrorRenderer

@MainActor
struct SurfaceKeyTests {
    private let sent = LinkBox<[Data]>([])
    private let view = MirrorSurfaceView(frame: .zero)

    init() { view.onControl = { [sent] message in sent.edit { $0.append(message) } } }

    private func key(_ type: NSEvent.EventType, _ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = [],
                     isARepeat: Bool = false) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: isARepeat, keyCode: code))
    }

    /// Message type 0 is a key, and its second byte is 0 for down and 1 for up.
    private var actions: [[UInt8]] { sent.value.map { Array($0.prefix(2)) } }

    @Test("The phone gets a key's release only after its press")
    func release() throws {
        view.keyUp(with: try key(.keyUp, "\r", 36))
        #expect(actions.isEmpty)
        view.keyDown(with: try key(.keyDown, "\r", 36))
        view.keyUp(with: try key(.keyUp, "\r", 36))
        view.keyUp(with: try key(.keyUp, "\r", 36))
        #expect(actions == [[0, 0], [0, 1]])
    }

    @Test("A letter pressed with Control is released even when Control went up first")
    func control() throws {
        view.keyDown(with: try key(.keyDown, "a", 0, .control))
        view.keyUp(with: try key(.keyUp, "a", 0))
        #expect(actions == [[0, 0], [0, 1]])
    }

    /// Command goes up. AppKit names the key and the modifiers that are left.
    private func commandUp(_ rest: NSEvent.ModifierFlags = []) throws {
        view.flagsChanged(with: try key(.flagsChanged, "", 55, rest))
    }

    /// Android's key code, bytes 2 to 5, and the repeat count, bytes 6 to 9.
    private var keycodes: [UInt8] { sent.value.map { $0[5] } }
    private var repeats: [UInt8] { sent.value.map { $0[9] } }

    @Test("Command-A and Command-C reach the phone with Command, and are released with it")
    func command() throws {
        // No keyUp comes while Command is down.
        view.keyDown(with: try key(.keyDown, "a", 0, .command))
        view.keyDown(with: try key(.keyDown, "c", 8, .command))
        #expect(sent.value == [29, 31].map { ScrcpyControlEncoder.injectKeycode(action: .down, keycode: $0, metaState: 0x10000) })
        view.flagsChanged(with: try key(.flagsChanged, "", 56, [.command, .shift]))
        #expect(actions.count == 2)
        try commandUp()
        #expect(actions == [[0, 0], [0, 0], [0, 1], [0, 1]] && keycodes == [29, 31, 29, 31])
        // Should AppKit report the release all the same, it is no second one.
        view.keyUp(with: try key(.keyUp, "c", 8))
        try commandUp()
        #expect(actions.count == 4)
    }

    @Test("Command-C twice while Command stays down is two whole presses")
    func commandTwice() throws {
        for _ in 0..<2 { view.keyDown(with: try key(.keyDown, "c", 8, .command)) }
        try commandUp()
        #expect(actions == [[0, 0], [0, 1], [0, 0], [0, 1]] && repeats == [0, 0, 0, 0])
    }

    @Test("A held arrow repeats, also after Shift, and is released once")
    func held() throws {
        view.keyDown(with: try key(.keyDown, "\u{F703}", 124))
        view.keyDown(with: try key(.keyDown, "\u{F703}", 124, isARepeat: true))
        view.flagsChanged(with: try key(.flagsChanged, "", 56, .shift))
        view.flagsChanged(with: try key(.flagsChanged, "", 56))
        view.keyDown(with: try key(.keyDown, "\u{F703}", 124, isARepeat: true))
        #expect(actions == [[0, 0], [0, 0], [0, 0]] && repeats == [0, 1, 1])
        // Command goes down and up meanwhile: the next repeat is a new press.
        try commandUp()
        view.keyDown(with: try key(.keyDown, "\u{F703}", 124, isARepeat: true))
        view.keyUp(with: try key(.keyUp, "\u{F703}", 124))
        #expect(actions.dropFirst(3) == [[0, 1], [0, 0], [0, 1]] && repeats.dropFirst(3) == [0, 0, 0])
    }

    @Test("A held key is released when the view or its window loses the keyboard, and only once")
    func focus() throws {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.makeFirstResponder(view)
        view.keyDown(with: try key(.keyDown, "\r", 36))
        window.makeFirstResponder(nil)
        #expect(actions == [[0, 0], [0, 1]])
        window.makeFirstResponder(view)
        view.keyDown(with: try key(.keyDown, "\r", 36))
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        #expect(actions == [[0, 0], [0, 1], [0, 0], [0, 1]])
        window.makeFirstResponder(nil)
        view.keyUp(with: try key(.keyUp, "\r", 36))
        #expect(actions.count == 4)
        // A view that moved on does not listen to its old window.
        window.contentView = nil
        view.keyDown(with: try key(.keyDown, "\r", 36))
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        #expect(actions.count == 5)
    }

    @Test("Typed text has no release")
    func text() throws {
        view.keyDown(with: try key(.keyDown, "a", 0))
        view.keyUp(with: try key(.keyUp, "a", 0))
        #expect(sent.value == [ScrcpyControlEncoder.injectText("a")])
    }

    @Test("Command-V types text into a field, because a locked phone has no clipboard. All else goes another way.")
    func paste() throws {
        let pasteboard = NSPasteboard(name: .init("mirror-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        var typed: [String] = [], others = 0
        view.pasteboard = pasteboard
        view.onText = { if case .edit(let edit) = $0 { typed.append(edit.text) } }
        view.onPaste = { others += 1; return true }
        pasteboard.clearContents()
        pasteboard.setString("hello", forType: .string)
        view.keyDown(with: try key(.keyDown, "v", 9, .command))
        #expect(typed.isEmpty && others == 1)
        view.received(TextField(field: 1, kind: .text, sequence: 0, text: "", selectionStart: 0, selectionEnd: 0, marked: false))
        view.keyDown(with: try key(.keyDown, "v", 9, .command))
        #expect(typed == ["hello"] && others == 1)
        // Finder adds the name of a copied file as text.
        pasteboard.clearContents()
        let file = NSPasteboardItem()
        file.setString("file:///tmp/a.jpg", forType: .fileURL)
        file.setString("a.jpg", forType: .string)
        pasteboard.writeObjects([file])
        view.keyDown(with: try key(.keyDown, "v", 9, .command))
        #expect(typed == ["hello"] && others == 2 && sent.value.isEmpty)
    }
}
