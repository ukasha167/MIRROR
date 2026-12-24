import AppKit

/// One card for VoiceOver: a button that opens the app, with an action that ends it.
final class SwitcherCardElement: NSAccessibilityElement {
    private let press: @MainActor () -> Void

    @MainActor
    init(_ card: SwitcherModel.Card, frame: CGRect, isSelected: Bool, parent: NSView, open: @escaping @MainActor () -> Void,
         end: @escaping @MainActor () -> Void) {
        press = open
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityLabel(card.name)
        setAccessibilityHelp("Brings the app to the front")
        setAccessibilityParent(parent)
        setAccessibilityFrameInParentSpace(frame)
        setAccessibilitySelected(isSelected)
        setAccessibilityCustomActions([NSAccessibilityCustomAction(name: "End app") {
            MainActor.assumeIsolated { end() }
            return true
        }])
    }

    override func accessibilityPerformPress() -> Bool {
        let press = self.press
        MainActor.assumeIsolated { press() }
        return true
    }
}

extension SwitcherView {
    override func accessibilityChildren() -> [Any]? {
        model.cards.indices.map { index in
            var frame = layout.frame(index, of: model.cards.count, scroll: scroll)
            frame.size.height += SwitcherLayout.header
            let id = model.cards[index].id
            return SwitcherCardElement(
                model.cards[index], frame: frame, isSelected: index == model.selected, parent: self,
                open: { [weak self] in self?.act(on: id) { $0.choose($1) } },
                end: { [weak self] in self?.act(on: id) { $0.end($1) } })
        }
    }

    override func accessibilitySelectedChildren() -> [Any]? {
        accessibilityChildren()?.filter { ($0 as? SwitcherCardElement)?.isAccessibilitySelected() == true }
    }

    /// The card may have moved since VoiceOver read it.
    private func act(on id: UInt32, _ action: (SwitcherModel, Int) -> Void) {
        if let index = model.cards.firstIndex(where: { $0.id == id }) { action(model, index) }
    }
}
