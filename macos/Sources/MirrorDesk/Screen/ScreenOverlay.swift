import AppKit
import SwiftUI

/// Everything that the Mac draws over the phone's picture: status bar, the bar that goes Home, the arrow of a
/// swipe back, and the card on a hidden screen. All other clicks go to the picture.
final class ScreenOverlay: NSView {
    let statusBar = StatusBarView()
    let homeBar = HomeBarView()
    let arrow = BackArrowView()
    private(set) var card: NSHostingView<HiddenCard>?
    var onBack: () -> Void = {}
    var onOpenOnPhone: () -> Void = {}

    var bars = PhoneBars() { didSet { if bars != oldValue { needsLayout = true } } }
    /// Points for each dp.
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { needsLayout = true } } }
    var corner: CGFloat = 0 { didSet { statusBar.corner = corner } }

    private static let fade = 0.2

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for view in [arrow, statusBar, homeBar] as [NSView] { addSubview(view) }
        statusBar.alphaValue = 0
        homeBar.alphaValue = 0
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
        homeBar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bottom)
        arrow.frame = bounds
        placeCard()
    }

    func show(_ state: ScreenState) {
        statusBar.status = state.status
        statusBar.isOnLight = state.glance.topIsLight
        homeBar.isOnLight = state.glance.bottomIsLight
        fade(statusBar, to: state.showsStatusBar)
        fade(homeBar, to: state.showsHomeBar)
        showCard(state.isHidden ? state.front?.label ?? "" : nil)
    }

    private func fade(_ view: NSView, to isShown: Bool) {
        let alpha: CGFloat = isShown ? 1 : 0
        guard view.alphaValue != alpha else { return }
        guard window?.isVisible == true else { return view.alphaValue = alpha }
        NSAnimationContext.runAnimationGroup {
            $0.duration = Self.fade
            view.animator().alphaValue = alpha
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
            fade(card, to: true)
        }
        placeCard()
    }

    private func placeCard() {
        guard let card else { return }
        let size = card.fittingSize
        let width = min(size.width, bounds.width)
        card.frame = CGRect(x: (bounds.width - width) / 2, y: (bounds.height - size.height) / 2, width: width, height: size.height)
    }
}
