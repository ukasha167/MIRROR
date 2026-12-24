import AppKit
import Testing
@testable import MirrorRenderer

@MainActor
struct SurfaceKeyTests {
    private let sent = LinkBox<[Data]>([])
    private let view = MirrorSurfaceView(frame: .zero)

    init() { view.onControl = { [sent] message in sent.edit { $0.append(message) } } }

    private func key(_ type: NSEvent.EventType, _ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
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

    @Test("Typed text has no release")
    func text() throws {
        view.keyDown(with: try key(.keyDown, "a", 0))
        view.keyUp(with: try key(.keyUp, "a", 0))
        #expect(sent.value == [ScrcpyControlEncoder.injectText("a")])
    }
}
