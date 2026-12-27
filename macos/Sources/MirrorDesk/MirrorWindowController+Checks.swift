import AppKit
import CoreGraphics
import CoreVideo
import MirrorLink
import MirrorRenderer

/// For `mirror-desk switcher-check` and `resize-check`: the real window, without a place on screen.
extension MirrorWindowController {
    /// One card as the user would see it.
    package struct SeenCard {
        package let name: String
        package let package: String
        package let task: Int
        /// Nil while the picture is on its way, and for an app that blocks screenshots.
        package let picture: CGImage?
        package let hasIcon: Bool
        package let isWaiting: Bool
    }

    /// Starts the session as `show` does. The window stays off the screen.
    package func startHidden() {
        if isDesk { sizeDeskWindow() }
        startSession()
    }

    package var shownDisplay: Int? { displayID }
    package var isLive: Bool { status == .live || status == .weak }

    package func type(_ text: String) { session.sendControl(ScrcpyControlEncoder.injectText(text)) }
    package func pressRecents() { send(.recents) }
    package func pressHome() { send(.home) }

    // For `screen-check`.
    package func phoneLearned(_ look: PhoneLook, dpi: Double?) {
        phoneLearned(name: nil, size: nil, dpi: dpi, hole: look.hole, resizes: false)
    }
    package var frontApp: FrontApp? { screen.front }
    package var phoneStatus: PhoneStatus? { screen.status }
    package var phoneStyle: PhoneStyle? { screen.style }
    package var hasBars: Bool { screen.hasBars }
    package var isScreenHidden: Bool { screen.isHidden }
    /// What the next session would open.
    package var appToReopen: String? { lastApp }
    package func pressBack() { send(.back) }
    /// Without a key, whatever the screen shows.
    package func goBack() { session.ask(.goBack) }
    package func pressQuickSettings() { toggleQuickSettings() }
    package var quickValues: (wifi: Bool?, brightness: Double?, volume: Double?) {
        (quickSettings?.wifi, quickSettings?.brightness, quickSettings?.volume)
    }
    package func setQuick(volume: Double, brightness: Double) {
        quickSettings?.setSlider(.volume, to: volume)
        quickSettings?.setSlider(.brightness, to: brightness)
    }
    package func pressOpenOnPhone() { overlay?.onOpenOnPhone() }
    /// The space at the top and the bottom that the apps were asked to keep free, in pixels.
    package var space: ReserveBars? {
        guard let overlay, let dpi = wantedDisplay?.dpi else { return nil }
        return overlay.bars.request(dpi: Int(dpi))
    }

    package var picture: CVPixelBuffer? { surface.frames.shown }
    /// The size that the phone said its pictures have.
    package var pictureSize: CGSize { surface.videoSize }
    /// The display that the window wants now.
    package var wantedDisplay: ResizeDisplay? {
        guard case .desk(let width, let height, let dpi) = currentMode else { return nil }
        return ResizeDisplay(width: UInt16(width), height: UInt16(height), dpi: UInt16(dpi))
    }

    /// Gives the window another width, as a dragged edge does.
    package func drag(toDp width: CGFloat) {
        window.setContentSize(CGSize(width: width * scale.zoom, height: window.frame.height))
    }
    /// The picture's place in the window, in points.
    package var shownSize: CGSize { surface.bounds.size }
    package func pressPhoneSize() { perform(.phoneSize) }
    package func pressSmaller() { perform(.smaller) }

    /// Nil while the switcher is closed or its list is on its way.
    package var seenCards: [SeenCard]? {
        guard let model = switcher?.model, model.state == .open else { return nil }
        return model.cards.map {
            SeenCard(name: $0.name, package: $0.package, task: Int($0.id), picture: $0.image, hasIcon: $0.icon != nil, isWaiting: $0.isWaiting)
        }
    }

    /// The task that Return would open.
    package var selectedTask: Int? {
        guard let model = switcher?.model, model.cards.indices.contains(model.selected) else { return nil }
        return Int(model.cards[model.selected].id)
    }

    package func chooseCard(task: Int) {
        guard let model = switcher?.model, let index = model.cards.firstIndex(where: { Int($0.id) == task }) else { return }
        model.choose(index)
    }

    package func endCard(task: Int) {
        guard let model = switcher?.model, let index = model.cards.firstIndex(where: { Int($0.id) == task }) else { return }
        model.end(index)
    }

    /// The cards at two pixels a point, without the blur behind them, which exists only on screen.
    package func drawSwitcher(isDark: Bool) -> CGImage? {
        guard let switcher, !switcher.cards.isEmpty else { return nil }
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        switcher.viewDidChangeEffectiveAppearance()
        let size = switcher.bounds.size
        guard let context = CGContext(data: nil, width: Int(size.width) * 2, height: Int(size.height) * 2, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: 2, y: 2)
        context.setFillColor(gray: isDark ? 0.17 : 0.86, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        for card in switcher.cards.map(\.layer) {
            context.saveGState()
            context.translateBy(x: card.frame.minX, y: card.frame.minY)
            card.render(in: context)
            context.restoreGState()
        }
        return context.makeImage()
    }
}
