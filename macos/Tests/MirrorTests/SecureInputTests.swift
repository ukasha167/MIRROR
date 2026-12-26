import AppKit
import MirrorLink
import Testing
@testable import MirrorRenderer

@MainActor
struct SecureInputTests {
    /// A window that has the keyboard when the test says so.
    private final class KeyWindow: NSWindow {
        var hasKeys = true
        override var isKeyWindow: Bool { hasKeys }
        override var canBecomeKey: Bool { true }

        func give(_ keys: Bool) {
            hasKeys = keys
            NotificationCenter.default.post(name: keys ? NSWindow.didBecomeKeyNotification : NSWindow.didResignKeyNotification, object: self)
        }
    }

    private let calls = LinkBox<[Bool]>([])
    private let window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
    private let view = MirrorSurfaceView(frame: CGRect(x: 0, y: 0, width: 100, height: 200))

    init() {
        window.isReleasedWhenClosed = false
        view.secureInput.apply = { [calls] isOn in
            calls.edit { $0.append(isOn) }
            return true
        }
        window.contentView = view
        window.makeFirstResponder(view)
    }

    private func enter(_ kind: TextKind, _ number: UInt32 = 1) {
        view.received(TextField(field: number, kind: kind, sequence: 0, text: "", selectionStart: 0, selectionEnd: 0, marked: false))
    }

    @Test("A password field turns it on once, and any other field or none turns it off")
    func fields() {
        enter(.text)
        #expect(calls.value.isEmpty)
        enter(.password, 2)
        enter(.password, 3)
        #expect(calls.value == [true])
        enter(.text, 4)
        #expect(calls.value == [true, false])
        enter(.password, 5)
        enter(.none, 0)
        #expect(calls.value == [true, false, true, false])
    }

    @Test("Another window in front takes it away from the Mac's other programs no longer")
    func otherWindow() {
        enter(.password)
        window.give(false)
        #expect(calls.value == [true, false])
        enter(.password, 2)
        #expect(!view.secureInput.isOn)
        window.give(true)
        #expect(view.secureInput.isOn)
    }

    @Test("It is off while the keys go to another view, after the session, and without a window")
    func ends() {
        enter(.password)
        window.makeFirstResponder(nil)
        #expect(!view.secureInput.isOn)
        window.makeFirstResponder(view)
        #expect(view.secureInput.isOn)
        view.forgetText()
        #expect(!view.secureInput.isOn)
        enter(.password, 2)
        window.contentView = nil
        #expect(!view.secureInput.isOn && calls.value.filter { $0 }.count == calls.value.filter { !$0 }.count)
    }

    @Test("macOS refuses: it is not counted as on")
    func refused() {
        view.secureInput.apply = { [calls] isOn in
            calls.edit { $0.append(isOn) }
            return false
        }
        enter(.password)
        enter(.none, 0)
        #expect(calls.value == [true] && !view.secureInput.isOn)
    }
}
