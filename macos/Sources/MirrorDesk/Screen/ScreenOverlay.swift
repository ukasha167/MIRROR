import AppKit
import MirrorLink
import SwiftUI

/// Everything that the Mac draws over the phone's picture: status bar, the bar that goes Home, the arrow of a
/// swipe back, and the card on a hidden screen. All other clicks go to the picture.
final class ScreenOverlay: NSView {
    let statusBar = StatusBarView()
    let homeBar = HomeBarView()
    let arrow = BackArrowView()
    /// The screen before this one, during a swipe back.
    let preview = BackPreviewView()
    /// Under the clock, for an app that draws there although the space is the bar's.
    let shade = ShadeView()
    /// A swipe down from the clock.
    let topStrip = TopStripView()
    /// Floating Liquid Glass Quick Settings sheet (Cmd-4 or toolbar button).
    let quickSettings = QuickSettingsHostView()
    private(set) var card: NSHostingView<HiddenCard>?
    private(set) var confirm: NSHostingView<ConfirmCard>?
    private(set) var inUse: (task: UInt32, view: InUseView)?
    var onBack: () -> Void = {}
    var onOpenOnPhone: () -> Void = {}
    /// The app comes back from the phone.
    var onUseHere: (UInt32) -> Void = { _ in }
    /// What the app in use covers, blurred.
    var blurredPicture: () -> CGImage? = { nil }
    var phoneName = ""
    /// The phone's icon shape, as `AppLook.iconCorner`.
    var iconCorner: () -> CGFloat = { 0.5 }

    var bars = PhoneBars() { didSet { if bars != oldValue { needsLayout = true } } }
    /// Points for each dp.
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { needsLayout = true } } }

    /// The Mac's own Home, and whether its wallpaper needs dark letters.
    enum Home { case none, light, dark }
    var home = Home.none
    /// The lower edge of its wallpaper is light.
    var homeIsLightBelow = false
    /// Home has buttons where the clock is.
    var homeCoversStatus = false
    /// The clock goes while the App Switcher is there.
    var hidesStatus = false { didSet { if hidesStatus != oldValue { fadeBars(); placeStrip() } } }
    private var showsStatus = false, showsHomeBar = false, showsShade = false
    /// An iPhone shows neither its clock nor its bar under Control Centre.
    private var quickShare: CGFloat = 0 { didSet { if quickShare != oldValue { followQuick() } } }

    private static let fade = 0.2

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for view in [preview, shade, arrow, statusBar, topStrip, homeBar, quickSettings] as [NSView] { addSubview(view) }
        shade.alphaValue = 0
        statusBar.alphaValue = 0
        homeBar.alphaValue = 0
        quickSettings.onShare = { [weak self] in self?.quickShare = $0 }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    override func layout() {
        super.layout()
        statusBar.zoom = zoom
        homeBar.zoom = zoom
        let (top, bottom) = (bars.top * zoom, bars.bottom * zoom)
        statusBar.frame = CGRect(x: 0, y: bounds.height - top, width: bounds.width, height: top)
        topStrip.frame = statusBar.frame
        shade.frame = CGRect(x: 0, y: bounds.height - top * 1.4, width: bounds.width, height: top * 1.4)
        homeBar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bottom)
        arrow.zoom = zoom
        arrow.frame = bounds
        preview.frame = bounds
        quickSettings.topInset = top
        quickSettings.frame = bounds
        inUse?.view.frame = bounds
        placeCard()
    }

    func show(_ state: ScreenState) {
        statusBar.status = state.status
        statusBar.style = state.style
        if quickSettings.model.status != state.status { quickSettings.model.status = state.status }
        if let style = state.style { arrow.colours = BackArrowView.Colours(style) }
        // The shade over an app in use is dark.
        let onHome = home != .none
        statusBar.isOnLight = (onHome ? home == .light : state.glance.topIsLight) && state.away == nil
        homeBar.isOnLight = (onHome ? homeIsLightBelow : state.glance.bottomIsLight) && state.away == nil
        homeBar.isOnHome = onHome || state.isHome
        homeBar.hidesBar = onHome && !hidesStatus
        showsStatus = onHome || state.showsStatusBar
        showsHomeBar = onHome || state.showsHomeBar
        shade.isLight = statusBar.isOnLight
        showsShade = showsStatus && !onHome && state.away == nil && state.glance.topIsMixed
        fadeBars()
        let asks = state.confirms && state.away == nil && !onHome
        showConfirm(asks ? state.front?.label ?? "" : nil)
        // Such an app often hides its screen as well.
        showCard(state.isHidden && state.away == nil && !onHome && !asks ? state.front?.label ?? "" : nil)
        showInUse(state.away)
        placeStrip()
    }

    /// Home and the App Switcher have their own swipes, and the message of an app in use has none.
    private func placeStrip() { topStrip.isHidden = home != .none || hidesStatus || inUse != nil }

    private func fadeBars() {
        for (view, isShown) in barsShown { fade(view, to: isShown ? besideQuick : 0) }
    }

    private var barsShown: [(NSView, Bool)] {
        [(statusBar, showsStatus && !hidesStatus && !(home != .none && homeCoversStatus)), (homeBar, showsHomeBar), (shade, showsShade && !hidesStatus)]
    }

    /// They go while Quick Settings comes, at the pace of the hand.
    private var besideQuick: CGFloat { 1 - ramp(quickShare, from: 0, to: 0.5) }

    private func followQuick() {
        for (view, isShown) in barsShown where isShown { view.alphaValue = besideQuick }
    }

    private func fade(_ view: NSView, to alpha: CGFloat) {
        guard view.alphaValue != alpha else { return }
        guard window?.isVisible == true else { return view.alphaValue = alpha }
        NSAnimationContext.runAnimationGroup {
            $0.duration = Self.fade
            view.animator().alphaValue = alpha
        }
    }

    // MARK: - An app in use on the phone

    private static let inUseFade = 0.3

    private func showInUse(_ app: AppOnPhone?) {
        guard app?.task != inUse?.task else { return }
        if let old = inUse?.view {
            NSAnimationContext.runAnimationGroup {
                $0.duration = Self.inUseFade
                old.animator().alphaValue = 0
            } completionHandler: { MainActor.assumeIsolated { old.removeFromSuperview() } }
        }
        inUse = nil
        guard let app else { return }
        let view = InUseView(app: app.label, icon: PhonePicture.icon(app.icon), iconCorner: iconCorner(), phone: phoneName, behind: blurredPicture()) { [weak self] in
            self?.onUseHere(app.task)
        }
        view.frame = bounds
        view.alphaValue = 0
        addSubview(view, positioned: .below, relativeTo: arrow)
        inUse = (app.task, view)
        NSAnimationContext.runAnimationGroup {
            $0.duration = window?.isVisible == true ? Self.inUseFade : 0
            view.animator().alphaValue = 1
        }
    }

    // MARK: - The card

    /// Nil: no card.
    private func showCard(_ app: String?) {
        guard let app else {
            card?.removeFromSuperview()
            card = nil
            return
        }
        let content = HiddenCard(app: app, back: { [weak self] in self?.onBack() }, openOnPhone: { [weak self] in self?.onOpenOnPhone() })
        if let card {
            card.rootView = content
        } else {
            let card = NSHostingView(rootView: content)
            card.alphaValue = 0
            addSubview(card)
            self.card = card
            fade(card, to: 1)
        }
        placeCard()
    }

    private func showConfirm(_ app: String?) {
        guard let app else {
            confirm?.removeFromSuperview()
            confirm = nil
            return
        }
        guard confirm?.rootView.app != app else { return }
        confirm?.removeFromSuperview()
        let card = NSHostingView(rootView: ConfirmCard(app: app))
        card.alphaValue = 0
        addSubview(card)
        confirm = card
        fade(card, to: 1)
        placeCard()
    }

    private func placeCard() {
        for card in [card, confirm] as [NSView?] { if let card { place(card) } }
    }

    private func place(_ card: NSView) {
        let size = card.fittingSize
        let width = min(size.width, bounds.width)
        card.frame = CGRect(x: (bounds.width - width) / 2, y: (bounds.height - size.height) / 2, width: width, height: size.height)
    }
}

extension BackArrowView.Colours {
    /// Android's colours from the phone's theme. A part that the phone does not know stays grey.
    init(_ style: PhoneStyle) {
        func colour(_ value: UInt32) -> CGColor? {
            guard value >> 24 > 0 else { return nil }
            func part(_ shift: UInt32) -> CGFloat { CGFloat(value >> shift & 0xFF) / 255 }
            return CGColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: part(24))
        }
        if let arrow = colour(style.backArrow), let disc = colour(style.backDisc) { (self.arrow, self.disc) = (arrow, disc) }
    }
}
