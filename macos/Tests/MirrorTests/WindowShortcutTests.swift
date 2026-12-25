import AppKit
import Testing
@testable import MirrorDesk

@MainActor
struct WindowShortcutTests {
    private func shortcut(_ key: String, _ code: UInt16 = 0, _ flags: NSEvent.ModifierFlags = .command,
                          desk: Bool = true) throws -> WindowShortcut? {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
        return WindowShortcut(event, buttons: NavigationButtons.Button.forMode(desk: desk))
    }

    @Test("The keys of iPhone Mirroring work, and the older ones still do")
    func keys() throws {
        #expect(try shortcut("1", 18) == .button(.home) && shortcut("2", 19) == .button(.recents) && shortcut("3", 20) == .search)
        #expect(try shortcut("h") == .button(.home) && shortcut("s") == .button(.recents) && shortcut("b") == .button(.back))
        #expect(try shortcut("k") == .button(.apps) && shortcut("n") == nil)
        #expect(try shortcut("n", desk: false) == .button(.notifications) && shortcut("k", desk: false) == nil)
        #expect(try shortcut("=") == .larger && shortcut("+") == .larger && shortcut("+", 24, [.command, .shift]) == .larger)
        #expect(try shortcut("-") == .smaller && shortcut("0", 29) == .defaultSize && shortcut("9", 25) == .phoneSize)
        #expect(try shortcut("w") == .close && shortcut("m") == .minimize && shortcut("f", 3, [.command, .control]) == .fullScreen)
        #expect(try shortcut("t", 17, [.command, .option]) == .toolbar)
    }

    @Test("A French keyboard gives digits by their place")
    func french() throws {
        #expect(try shortcut("&", 18) == .button(.home) && shortcut("é", 19) == .button(.recents) && shortcut("à", 29) == .defaultSize && shortcut("ç", 25) == .phoneSize)
    }

    @Test("Everything else is for the phone or the main menu")
    func others() throws {
        for key in ["v", "c", "8", "q"] { #expect(try shortcut(key) == nil) }
        for flags in [[], .shift, .control, [.command, .shift], [.command, .option]] as [NSEvent.ModifierFlags] {
            #expect(try shortcut("1", 18, flags) == nil && shortcut("h", 4, flags) == nil)
        }
    }
}
