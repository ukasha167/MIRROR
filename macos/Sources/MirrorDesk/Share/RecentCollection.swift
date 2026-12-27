import AppKit

/// The grid of recent files for the keyboard: arrows choose, Return and Space save in Downloads, Escape leaves.
final class RecentCollection: NSCollectionView {
    var onOpen: (Set<IndexPath>) -> Void = { _ in }
    var onLeave: () -> Bool = { false }

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 36, 76, 49: if !event.isARepeat { onOpen(selectionIndexPaths) }
        case 53: if !onLeave() { super.keyDown(with: event) }
        case 48: if event.modifierFlags.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
        default: super.keyDown(with: event)
        }
    }

    /// Something is chosen from the start, so that the arrows and Return have a place to begin.
    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if selectionIndexPaths.isEmpty, numberOfSections > 0, numberOfItems(inSection: 0) > 0, NSApp?.currentEvent?.type == .keyDown {
            selectItems(at: [IndexPath(item: 0, section: 0)], scrollPosition: .top)
        }
        return true
    }
}
