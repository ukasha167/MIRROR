import AppKit

/// What the cards of the App Switcher show.
extension SwitcherView {
    func show(_ info: SwitcherModel.Card) {
        guard let card = cards.first(where: { $0.id == info.id }) else { return }
        still {
            var new = look(info)
            // The window's own picture is newer than the one that the phone sends.
            if card.card.hasPicture, info.isVisible { new.last = card.card.look.last }
            card.card.show(new)
            card.showIcon()
        }
    }

    func pressedKey() {
        usesKeys = true
        showSelection()
    }

    func showSelection() {
        still { for (index, card) in cards.enumerated() { card.isSelected = usesKeys && index == model.selected } }
    }

    /// For clicks and tests: where a card is on its way to, or is.
    func rect(_ index: Int) -> CGRect {
        guard cards.indices.contains(index) else { return .zero }
        return cards[index].card.place.rect
    }
}
