import AppKit
import QuartzCore

/// Where an app lands on Home, and where it comes from.
struct IconPlace {
    var rect: CGRect
    /// Nil: there is no icon to turn into, as for an app that is not on Home. The card fades away instead.
    var hasIcon = true
}

/// Moves one app between its icon, the hand on the bar, the App Switcher and the whole window. While an app rests in
/// the window this view is empty, and the phone's picture is under it.
@MainActor
final class AppStageView: NSView {
    enum State: Equatable {
        case empty
        /// On the way to the whole window, or there and still without a picture from the phone.
        case opening
        /// A hand moves it.
        case held
        case closing
    }

    private(set) var state = State.empty
    private(set) var card: AppCard?
    private(set) var motion: CardMotion?
    private(set) lazy var clock = MotionClock(self)
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var phoneCorner: CGFloat = ChromeLayout.corner
    var zoom: CGFloat = 1
    /// Connects a layer with the phone's live picture. Nil ends it.
    var feed: (CALayer?) -> Void = { _ in }
    /// The app fills the window with its live picture.
    var onOpened: () -> Void = {}
    /// The app is in its icon. The icon on Home comes back.
    var onClosed: () -> Void = {}

    /// The icon that the card is or was, for the change between icon and app.
    private var iconPlace: IconPlace?
    private var fade = Spring(1, response: 0.2)
    /// How dark a card of the App Switcher was. It gets light on its way.
    private var startDim: CGFloat = 0
    private static let liveFade = 0.12
    /// Waits for the card to fill the window.
    private var onWhole: ((AppCard) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        clock.onStep = { [weak self] in self?.step($0) ?? false }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Home can be used again as soon as an app is on its way there.
    override func hitTest(_ point: NSPoint) -> NSView? { state == .opening || state == .held ? self : nil }
    override func mouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard state != .empty, card?.full != newSize else { return }
        card?.resize(newSize, zoom: zoom)
        if state == .opening { aimAtWindow(.open) }
    }

    var whole: CardPlace { CardPlace(rect: bounds, corner: phoneCorner) }

    // MARK: - Opening

    /// The app grows out of its icon. `showLive` ends the wait for the phone.
    func open(_ look: AppLook, from icon: IconPlace) {
        let corner = icon.rect.width * look.iconCorner
        begin(look, at: reducesMotion() ? whole : CardPlace(rect: icon.rect, corner: corner))
        iconPlace = icon
        if reducesMotion() {
            fade.set(0)
            fade.aim(1)
        }
        state = .opening
        if let card { still { blend(card) } }
        aimAtWindow(.open)
    }

    /// The app grows from a card of the App Switcher, or goes back into the window from under the hand.
    func open(_ card: AppCard, hand: CGVector = .zero) {
        let dim = card.dim
        take(card)
        startDim = dim
        still { card.dim = dim }
        state = .opening
        aimAtWindow(.grow, hand: hand)
    }

    /// The phone shows the app now.
    func showLive() {
        guard state == .opening, let card, !card.isLive else { return }
        feed(card.live)
        card.goLive(fade: Self.liveFade)
        clock.run()
    }

    /// Runs `work` as soon as the opening card fills the window. A card that turns around drops it.
    func whenWhole(_ work: @escaping (AppCard) -> Void) {
        guard state == .opening, let card else { return }
        if motion?.rests != false { return work(card) }
        onWhole = work
        clock.run()
    }

    private func aimAtWindow(_ speed: CardMotion.Speed, hand: CGVector = .zero) {
        motion?.aim(whole, speed, hand: hand)
        clock.run()
    }

    // MARK: - Under the hand

    /// The app leaves the window. `card` shows its last picture.
    func hold(_ card: AppCard) {
        take(card)
        state = .held
        onWhole = nil
    }

    func move(to place: CardPlace) {
        guard state == .held, let card else { return }
        motion = CardMotion(place)
        still { card.move(to: place) }
    }

    /// The hand let go too early: back into the window.
    func putBack(hand: CGVector = .zero) {
        guard state == .held else { return }
        state = .opening
        motion?.aim(whole, .back, hand: hand)
        clock.run()
    }

    // MARK: - Closing

    /// The app shrinks into `icon`, from wherever it is now. Nil: into the middle, fading.
    func close(_ card: AppCard? = nil, into icon: IconPlace?, hand: CGVector = .zero) {
        if let card { take(card) }
        guard let card = self.card, state != .closing else { return }
        // The phone shows Home next, and that is not for this card.
        feed(nil)
        state = .closing
        onWhole = nil
        iconPlace = icon
        if reducesMotion() {
            fade.aim(0)
        } else if let icon {
            motion?.aim(CardPlace(rect: icon.rect, corner: icon.rect.width * card.look.iconCorner), .close, hand: hand)
        } else {
            let small = CGSize(width: bounds.width * 0.3, height: bounds.height * 0.3)
            let middle = CGRect(x: bounds.midX - small.width / 2, y: bounds.midY - small.height / 2, width: small.width, height: small.height)
            motion?.aim(CardPlace(rect: middle, corner: phoneCorner * 0.4), .close, hand: hand)
        }
        clock.run()
    }

    /// Gives the card away, for the App Switcher.
    func release() -> AppCard? {
        defer { clear() }
        return card
    }

    func clear() {
        clock.stop()
        if state != .empty { feed(nil) }
        card?.layer.removeFromSuperlayer()
        (card, motion, iconPlace, state) = (nil, nil, nil, .empty)
        fade.set(1)
        startDim = 0
        onWhole = nil
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    // MARK: - Steps

    private func begin(_ look: AppLook, at place: CardPlace) {
        clear()
        take(AppCard(look, full: bounds.size, zoom: zoom, at: place))
    }

    private func take(_ card: AppCard) {
        if self.card !== card { clear() }
        still {
            card.dim = 0
            card.hasShadow = false
            layer?.addSublayer(card.layer)
        }
        self.card = card
        if motion?.place != card.place { motion = CardMotion(card.place) }
    }

    private func step(_ time: CGFloat) -> Bool {
        guard let card, var motion else { return false }
        motion.step(time)
        fade.step(time)
        let rests = motion.rests && fade.rests(within: 0.01)
        self.motion = motion
        card.move(to: rests ? motion.target : motion.place)
        blend(card)
        guard rests else { return true }
        switch state {
        case .opening where card.isLive:
            onOpened()
            clear()
        case .closing:
            clear()
            onClosed()
        case .opening:
            let work = onWhole
            onWhole = nil
            work?(card)
        case .held, .empty: break
        }
        return false
    }

    /// The change between icon and app is the same on both ways, so an animation that turns around shows no jump.
    private func blend(_ card: AppCard) {
        let share = grown
        card.iconShare = iconPlace?.hasIcon == true && !reducesMotion() ? 1 - ramp(share, from: 0.2, to: 0.45) : 0
        let isLost = state == .closing && iconPlace?.hasIcon != true && !reducesMotion()
        if startDim > 0 { card.dim = startDim * min(max((1 - share) * 2, 0), 1) }
        card.alpha = isLost ? ramp(share, from: 0.05, to: 0.5) : fade.value
    }

    /// 0 in the icon, 1 in the whole window.
    var grown: CGFloat {
        guard let motion, bounds.width > 0 else { return 1 }
        let least = iconPlace?.rect.width ?? bounds.width * 0.3
        return (motion.width.value - least) / max(1, bounds.width - least)
    }
}
