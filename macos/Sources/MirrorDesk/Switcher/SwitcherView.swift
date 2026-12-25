import AppKit
import QuartzCore

/// The App Switcher: a card for each app, over the blurred Home. `SwitcherView+Input.swift` holds mouse, trackpad and
/// keyboard, `SwitcherAccessibility.swift` VoiceOver. Hidden, it has no cards and costs nothing.
///
/// An app that comes from the window is not a new picture: the stage gives its card, and gets it back at the end.
@MainActor
final class SwitcherView: NSView {
    /// What happens with the cards at the end.
    enum End: Equatable { case home, back }

    let model = SwitcherModel()
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The switcher is gone.
    var onClose: () -> Void = {}
    /// The card of the app in front, from the window. Nil from Home.
    var takeCard: () -> AppCard? = { nil }
    /// A card grows into the window. `isNew`: the phone has to bring that app first. False: nobody can do that, and the
    /// cards fade away over the picture.
    var openCard: (AppCard, _ isNew: Bool) -> Bool = { _, _ in false }
    /// Icon, name and colours for a card.
    var look: (SwitcherModel.Card) -> AppLook = { AppLook(package: $0.package, name: $0.name, icon: $0.icon, last: $0.image) }
    /// What lies behind the cards in a window without a Home of the Mac's.
    var backdrop: () -> CGImage? = { nil }
    var phoneCorner: CGFloat = ChromeLayout.corner
    var zoom: CGFloat = 1

    private(set) lazy var clock = MotionClock(self)
    private(set) var cards: [SwitcherCard] = []
    /// Cards on their way out.
    private var leaving: [SwitcherCard] = []
    private(set) var layout = SwitcherLayout(bounds: .zero)
    /// The number of the card in front.
    var front = Spring(0, response: 0.4)
    /// 0: the cards are outside, on the left. 1: in their places.
    private var entry = Spring(0, response: 0.42)
    /// 1: the first card is where the hand or the window has it. 0: in its place.
    private var adopted = Spring(0, response: 0.4, damping: 0.88)
    private(set) var heldPlace: CardPlace?
    private var shade = Spring(0, response: 0.35)
    /// The switcher shows once this is true and the phone has sent its list.
    private(set) var isWanted = false
    private var isClosing = false
    /// The selection shows once the user presses a key.
    var usesKeys = false
    var gesture: Gesture?
    var wheelRest = 0.0
    private let behind = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        behind.contentsGravity = .resizeAspectFill
        behind.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        behind.opacity = 0
        behind.actions = ["contents": NSNull(), "opacity": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(behind)
        isHidden = true
        clock.onStep = { [weak self] in self?.step($0) ?? false }
        model.onChange = { [weak self] in self?.changed($0) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("App switcher")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    /// The cards are layers, so every click is for this view.
    override func hitTest(_ point: NSPoint) -> NSView? { isClosing || super.hitTest(point) == nil ? nil : self }

    var isShown: Bool { !isHidden && !isClosing }

    // MARK: - Opening

    /// Asks the phone for its apps. They show with `present`.
    func prepare() { model.open() }

    /// The cards come in as soon as they are known.
    func present() {
        isWanted = true
        if model.state == .open { showCards() } else { model.open() }
    }

    /// Nothing was shown yet, and nothing will be.
    func cancel() {
        guard !isShown else { return }
        isWanted = false
        model.close()
    }

    private func changed(_ change: SwitcherModel.Change) {
        switch change {
        case .opened: if isWanted { showCards() }
        case .picture(let index): show(model.cards[index])
        case .selected:
            showSelection()
            front.aim(CGFloat(model.selected), response: 0.4)
            clock.run()
        case .removed(let index): remove(index)
        case .closed(let chosen): hide(chosen)
        }
        guard isShown else { return }
        NSAccessibility.post(element: self, notification: change == .selected ? .selectedChildrenChanged : .layoutChanged)
    }

    private func showCards() {
        let isNew = !isShown
        let old = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        layout = SwitcherLayout(bounds: bounds.size)
        let fromWindow = isNew && model.cards.first?.isVisible == true ? takeCard() : nil
        still {
            if isNew { clear() }
            for card in cards where !model.cards.contains(where: { $0.id == card.id }) { card.layer.removeFromSuperlayer() }
            cards = model.cards.enumerated().map { index, info in
                if let same = old[info.id], !isNew { return same }
                let own = index == 0 && info.isVisible ? fromWindow : nil
                let place = CardPlace(rect: layout.rect(CGFloat(index)), corner: corner)
                let card = own ?? AppCard(look(info), full: bounds.size, zoom: zoom, at: place)
                return SwitcherCard(info, card: card, slot: index, scale: window?.backingScaleFactor ?? 2)
            }
            for (index, card) in cards.enumerated() {
                card.slot.aim(CGFloat(index))
                // Each older one goes under all the others.
                layer?.insertSublayer(card.layer, above: behind)
            }
            behind.contents = backdrop()
            behind.isHidden = behind.contents == nil
        }
        isHidden = false
        isClosing = false
        if isNew {
            usesKeys = false
            shownBefore = fromWindow == nil ? nil : cards.first?.id
            front.set(0)
            entry.set(reducesMotion() ? 1 : 0)
            if let fromWindow, cards.first?.card === fromWindow {
                heldPlace = heldPlace ?? fromWindow.place
                adopted.set(1)
                // A hand that still holds it lets go later.
                if !isHeld { adopted.aim(0) }
            }
        }
        entry.aim(1, response: 0.42)
        shade.aim(1)
        showSelection()
        still { place() }
        window?.makeFirstResponder(self)
        clock.run()
    }

    // MARK: - A hand on the first card

    private(set) var isHeld = false

    /// The hand on the bar moves the first card, also before the cards are there.
    func hold(at place: CardPlace) {
        isHeld = true
        heldPlace = place
        guard isShown else { return }
        still { self.place() }
    }

    /// The hand let go, and the card goes to its place in the row.
    func letGo() {
        isHeld = false
        adopted.aim(0)
        if isShown { clock.run() }
    }

    // MARK: - Closing

    private var end = End.back

    /// `end` says what happens with the app that came from the window.
    func close(_ end: End) {
        self.end = end
        isHeld = false
        model.close()
    }

    /// The card of the app that the window showed, out of the row. For the way Home.
    func releaseFront() -> AppCard? {
        guard isShown, let first = cards.first, first.id == shownBefore else { return nil }
        return take(first)
    }

    private func take(_ card: SwitcherCard) -> AppCard {
        cards.removeAll { $0 === card }
        heldPlace = nil
        adopted.set(0)
        let own = card.card
        still {
            own.layer.removeFromSuperlayer()
            card.layer.removeFromSuperlayer()
        }
        return own
    }

    /// `chosen` is the app that comes to the front. Nil: none does.
    private func hide(_ chosen: UInt32?) {
        isWanted = false
        gesture = nil
        guard isShown else {
            heldPlace = nil
            isHeld = false
            return onClose()
        }
        isClosing = true
        // Back in the window: the app that came from there.
        let wanted = chosen ?? (end == .back ? shownBefore : nil)
        if let wanted, let card = cards.first(where: { $0.id == wanted }) {
            let index = card.slot.value
            // The others make room on both sides.
            for other in cards where other !== card { other.slot.aim(other.slot.value + (other.slot.value > index ? 1.2 : -1), response: 0.3) }
            if openCard(card.card, wanted != shownBefore) {
                _ = take(card)
            } else {
                card.lift.aim(0)
            }
            for other in cards { other.alpha.aim(0, response: 0.22) }
        } else {
            entry.aim(0, response: 0.36)
        }
        shade.aim(0, response: 0.3)
        end = .back
        shownBefore = nil
        clock.run()
        onClose()
    }

    /// The app that the window showed as the cards came in.
    private var shownBefore: UInt32?

    private func clear() {
        (cards + leaving).forEach { $0.layer.removeFromSuperlayer() }
        cards = []
        leaving = []
    }

    private func remove(_ index: Int) {
        guard cards.indices.contains(index) else { return }
        let gone = cards.remove(at: index)
        gone.isLeaving = true
        if gone.id == shownBefore { shownBefore = nil }
        gone.lift.aim(bounds.height, response: 0.4, damping: 1)
        if reducesMotion() { gone.alpha.aim(0) }
        leaving.append(gone)
        for (slot, card) in cards.enumerated() { card.slot.aim(CGFloat(slot)) }
        front.aim(min(front.target, CGFloat(max(0, cards.count - 1))))
        showSelection()
        clock.run()
    }

    // MARK: - Steps

    private var corner: CGFloat { layout.isDeck ? phoneCorner * SwitcherLayout.share : 14 }

    private func step(_ time: CGFloat) -> Bool {
        front.step(time)
        entry.step(time)
        adopted.step(time)
        shade.step(time)
        for card in cards + leaving {
            card.slot.step(time)
            card.lift.step(time)
            card.alpha.step(time)
        }
        place()
        leaving.removeAll { card in
            let isGone = card.lift.value > bounds.height * 0.95 || card.alpha.value < 0.01 || card.lift.rests(within: 1)
            if isGone { card.layer.removeFromSuperlayer() }
            return isGone
        }
        let moves = cards.contains { !$0.slot.rests(within: 0.002) || !$0.lift.rests(within: 0.5) || !$0.alpha.rests(within: 0.01) }
        let rests = !moves && leaving.isEmpty && front.rests(within: 0.002) && entry.rests(within: 0.002)
            && adopted.rests(within: 0.002) && shade.rests(within: 0.01)
        guard rests else { return true }
        settle()
        if isClosing {
            isHidden = true
            isClosing = false
            clear()
        }
        return false
    }

    /// The last bit of the way, so that the cards stand exactly in their places.
    private func settle() {
        front.set(front.target)
        entry.set(entry.target)
        adopted.set(adopted.target)
        shade.set(shade.target)
        for card in cards {
            card.slot.set(card.slot.target)
            card.lift.set(card.lift.target)
            card.alpha.set(card.alpha.target)
        }
        if adopted.value == 0 { heldPlace = nil }
        place()
    }

    /// Puts each card where its springs say.
    func place() {
        behind.opacity = Float(shade.value)
        for (index, card) in cards.enumerated() { place(card, isFirst: index == 0) }
        for card in leaving { place(card, isFirst: false) }
    }

    private func place(_ card: SwitcherCard, isFirst: Bool) {
        let place = card.slot.value - front.value
        var spot = CardPlace(rect: layout.rect(place), corner: corner)
        var header: CGFloat = 1
        let own = isFirst && heldPlace != nil ? adopted.value : 0
        if own != 0, let heldPlace {
            spot = CardPlace.mix(spot, heldPlace, own)
            header = 1 - ramp(own, from: 0.1, to: 0.7)
        } else {
            spot.rect.origin.x -= (1 - entry.value) * bounds.width * 0.95
        }
        spot.rect.origin.y += card.lift.value
        card.layer.isHidden = !layout.isSeen(place) && own == 0
        card.move(to: spot, nameShare: layout.nameShare(place), headerShare: header * layout.iconShare(place), dim: layout.dim(place) * (1 - min(max(own, 0), 1)))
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
}
