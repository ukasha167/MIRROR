import AppKit
import QuartzCore

/// The App Switcher over the picture of a desk window: a card for each app on the window's display.
/// `SwitcherView+Input.swift` holds mouse, trackpad and keyboard, `SwitcherAccessibility.swift` VoiceOver.
///
/// Hidden, it has no layers and costs nothing.
@MainActor
final class SwitcherView: NSView {
    let model = SwitcherModel()
    /// Tests replace it.
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The switcher closed. The window gives the keyboard back to the picture.
    var onClose: () -> Void = {}

    private let backdrop = NSVisualEffectView()
    private let row = NSView()
    private(set) var cards: [SwitcherCardLayer] = []
    private(set) var layout = SwitcherLayout(bounds: .zero, count: 0)
    private(set) var scroll: CGFloat = 0
    var hovered: Int? { didSet { if hovered != oldValue { showSelection() } } }
    var gesture: Gesture?
    /// The last gesture moved the row, so what the trackpad sends after it does too.
    var lastAxisWasAlong = false
    var trackingArea: NSTrackingArea?
    /// Counts openings, so that the end of a closing animation does not clear the next one.
    private var openings = 0
    /// The view fades out, and stays clear until the fade is taken away.
    private var isClosing = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        backdrop.material = .fullScreenUI
        backdrop.blendingMode = .withinWindow
        backdrop.state = .active
        let root = CALayer()
        root.masksToBounds = true
        row.layer = root
        row.wantsLayer = true
        for view in [backdrop, row] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        isHidden = true
        model.onChange = { [weak self] in self?.changed($0) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("App switcher")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    /// The cards are layers, so every click is for this view.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    // MARK: - What the model says

    private func changed(_ change: SwitcherModel.Change) {
        switch change {
        case .opened: showCards()
        case .picture(let index): still { cards[index].update(model.cards[index]) }
        case .selected:
            showSelection()
            scroll(to: layout.scroll(showing: model.selected, of: cards.count, from: scroll), animated: true)
        case .removed(let index): remove(index)
        case .closed(let chosen): hide(chosen: chosen)
        }
        NSAccessibility.post(element: self, notification: change == .selected ? .selectedChildrenChanged : .layoutChanged)
    }

    private func showCards() {
        let isNew = isHidden || cards.isEmpty
        openings += 1
        still {
            clear()
            layout = SwitcherLayout(bounds: bounds.size, count: model.cards.count)
            cards = model.cards.map { SwitcherCardLayer($0, size: layout.card, scale: window?.backingScaleFactor ?? 2) }
            scroll = layout.scroll(showing: model.selected, of: cards.count, from: 0)
            cards.forEach { row.layer?.addSublayer($0.layer) }
            place()
            colour()
            showSelection()
            alphaValue = 1
            isHidden = false
        }
        window?.makeFirstResponder(self)
        if isClosing {
            isClosing = false
            // Opened again half way: the new fade takes the place of the old one.
            layer?.add(Self.fade(from: layer?.presentation()?.opacity ?? 0, to: 1), forKey: "fade")
        }
        guard isNew else { return }
        layer?.add(Self.fade(from: 0, to: 1), forKey: "fade")
        guard !reducesMotion() else { return }
        // They come in from the left, as on an iPhone, and slow down.
        for card in cards {
            card.layer.add(Self.spring("transform.translation.x", from: -bounds.width, to: CGFloat(0), bounce: 0), forKey: "open")
        }
    }

    private func hide(chosen: Int?) {
        guard !isHidden else { return }
        gesture = nil
        hovered = nil
        let opening = openings
        isClosing = true
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, opening == self.openings else { return }
                self.isHidden = true
                self.isClosing = false
                self.still { self.clear() }
                self.layer?.removeAllAnimations()
            }
        }
        let fade = Self.fade(from: layer?.presentation()?.opacity ?? 1, to: 0)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        layer?.add(fade, forKey: "fade")
        if let chosen, cards.indices.contains(chosen), !reducesMotion() {
            // The app grows to where its live picture is.
            let card = cards[chosen].layer
            card.zPosition = 1
            card.add(Self.spring("transform.scale", from: 1, to: bounds.width / max(1, layout.card.width)), forKey: "open")
            card.add(Self.spring("position", from: card.position, to: CGPoint(x: bounds.midX, y: bounds.midY)), forKey: "move")
        }
        CATransaction.commit()
        onClose()
    }

    private func clear() {
        cards.forEach { $0.layer.removeFromSuperlayer() }
        cards = []
    }

    private func remove(_ index: Int) {
        let gone = cards.remove(at: index).layer
        hovered = nil
        let old = cards.map { $0.layer.presentation()?.position ?? $0.layer.position }
        still {
            scroll = layout.clamp(scroll, cards.count)
            place()
            showSelection()
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { gone.removeFromSuperlayer() } }
        let start = gone.presentation()?.position ?? gone.position
        still { gone.opacity = 0 }
        gone.add(Self.fade(from: 1, to: 0), forKey: "fade")
        if !reducesMotion() {
            gone.add(Self.spring("position", from: start, to: CGPoint(x: start.x, y: bounds.height + layout.card.height)), forKey: "move")
            for (card, position) in zip(cards, old) { card.layer.add(Self.spring("position", from: position, to: card.layer.position), forKey: "move") }
        }
        CATransaction.commit()
    }

    // MARK: - Places

    /// Puts each card where it belongs. `lift` raises the one under the fingers.
    func place(lift: (index: Int, by: CGFloat)? = nil) {
        for (index, card) in cards.enumerated() {
            let frame = layout.frame(index, of: cards.count, scroll: scroll)
            let up = lift?.index == index ? lift?.by ?? 0 : 0
            card.layer.position = CGPoint(x: frame.midX, y: frame.midY + SwitcherLayout.header / 2 + up)
            card.layer.opacity = Float(1 - min(0.6, max(0, up) / max(1, bounds.height)))
        }
    }

    /// Only inside `settle`.
    func setScroll(_ target: CGFloat) { scroll = layout.clamp(target, cards.count) }

    func scroll(to target: CGFloat, animated: Bool) {
        let target = layout.clamp(target, cards.count)
        guard target != scroll else { return }
        settle(animated: animated) { scroll = target }
    }

    /// Runs `change`, puts the cards in their places, and lets them spring there from where they are seen now.
    func settle(animated: Bool, _ change: () -> Void = {}) {
        let old = cards.map { $0.layer.presentation()?.position ?? $0.layer.position }
        still {
            change()
            place()
        }
        for (card, position) in zip(cards, old) {
            card.layer.removeAnimation(forKey: "move")
            guard animated, !reducesMotion(), position != card.layer.position else { continue }
            card.layer.add(Self.spring("position", from: position, to: card.layer.position), forKey: "move")
        }
    }

    /// The change shows at once, as for a card that follows the fingers.
    func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    private func showSelection() {
        still {
            for (index, card) in cards.enumerated() { card.show(selected: index == model.selected, hovered: index == hovered) }
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard !isHidden, model.state == .open, newSize != layout.bounds else { return }
        // The cards get a new size with the window.
        showCards()
    }

    // MARK: - Colours

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        still { colour() }
    }

    private func colour() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            MainActor.assumeIsolated { cards.forEach { $0.updateColors() } }
        }
    }

    // MARK: - Animations

    private static func spring(_ key: String, from: Any, to: Any, bounce: CGFloat = 0.12) -> CAAnimation {
        let spring = CASpringAnimation(perceptualDuration: 0.35, bounce: bounce)
        spring.keyPath = key
        spring.fromValue = from
        spring.toValue = to
        return spring
    }

    private static func fade(from: Float, to: Float) -> CAAnimation {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = to
        fade.duration = 0.18
        return fade
    }
}
