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

    /// The change shows at once, as for a card that follows the fingers.
    func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard !isHidden, newSize != layout.bounds else { return }
        layout = SwitcherLayout(bounds: newSize)
        still {
            for card in cards { card.card.resize(newSize, zoom: zoom) }
            place()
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
