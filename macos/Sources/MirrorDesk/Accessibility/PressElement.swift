import AppKit

/// Something that is only a layer on screen, as a button for VoiceOver. It lives as long as VoiceOver holds it, and asks
/// its view again for each press.
final class PressElement: NSAccessibilityElement {
    struct Action {
        let name: String
        let run: @MainActor () -> Void
    }

    private let press: @MainActor () -> Void

    @MainActor
    init(_ label: String, value: String? = nil, help: String? = nil, frame: CGRect, in parent: NSView, isSelected: Bool = false,
         actions: [Action] = [], press: @escaping @MainActor () -> Void) {
        self.press = press
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
        if let value { setAccessibilityValue(value) }
        if let help { setAccessibilityHelp(help) }
        setAccessibilityParent(parent)
        setAccessibilityFrameInParentSpace(frame)
        setAccessibilitySelected(isSelected)
        setAccessibilityCustomActions(actions.map { action in
            NSAccessibilityCustomAction(name: action.name) {
                MainActor.assumeIsolated { action.run() }
                return true
            }
        })
    }

    override func accessibilityPerformPress() -> Bool {
        let press = self.press
        MainActor.assumeIsolated { press() }
        return true
    }
}

/// The page of Home. VoiceOver goes up and down in it.
final class PageElement: NSAccessibilityElement {
    private let turn: @MainActor (Int) -> Void

    @MainActor
    init(page: Int, of count: Int, frame: CGRect, in parent: NSView, turn: @escaping @MainActor (Int) -> Void) {
        self.turn = turn
        super.init()
        setAccessibilityRole(.incrementor)
        setAccessibilityLabel(words("Page"))
        setAccessibilityValue(words("\(page + 1) of \(count)"))
        setAccessibilityParent(parent)
        setAccessibilityFrameInParentSpace(frame)
    }

    override func accessibilityPerformIncrement() -> Bool { go(1) }
    override func accessibilityPerformDecrement() -> Bool { go(-1) }

    private func go(_ step: Int) -> Bool {
        let turn = self.turn
        MainActor.assumeIsolated { turn(step) }
        return true
    }
}

extension NSView {
    /// VoiceOver reads it. Without VoiceOver nothing happens.
    func announce(_ text: String, isUrgent: Bool = false) {
        guard !text.isEmpty, let app = NSApp else { return }
        let priority = isUrgent ? NSAccessibilityPriorityLevel.high : .medium
        NSAccessibility.post(element: window ?? app, notification: .announcementRequested, userInfo: [.announcement: text, .priority: priority.rawValue])
    }

    /// The child under a point of the screen, for a view that draws its parts as layers. macOS asks on the main thread.
    nonisolated func child(at point: NSPoint) -> Any? {
        nonisolated(unsafe) var found: Any?
        MainActor.assumeIsolated {
            found = accessibilityChildren()?.first { ($0 as? any NSAccessibilityProtocol)?.accessibilityFrame().contains(point) == true } ?? self
        }
        return found
    }
}
