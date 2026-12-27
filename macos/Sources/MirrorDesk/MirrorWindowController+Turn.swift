import AppKit
import CoreVideo
import MirrorRenderer

/// The window turns with the app. Android has turned the display already when its first picture on its side arrives, so
/// nothing is asked of the phone here.
extension MirrorWindowController {
    /// A picture on its side follows its size after a few hundredths of a second, unless the app draws nothing.
    private static let pictureLimit = 0.5
    private static let blurLimit = 0.6
    /// The phone turns the display back by itself when Home is in front.
    private static let returnLimit = 1.0

    var isWindowTurned: Bool { turn.upright != nil }

    /// Pictures of another size follow.
    func displayChanged(to size: CGSize) {
        guard turn.isTurned(size) else { return }
        turn.asked = size
        if isOnMacHome { return homeTurned() }
        // The screen does not turn. The picture keeps its shape between black bars.
        if chrome.isFullScreen { return surface.fillsView = size.isWide == surface.bounds.size.isWide }
        if isMacHomeActive, homeScene == .opening { return turn.waits.toggle() }
        turnWithPicture(size)
    }

    /// The Mac's Home stands as the user has the window, whatever the phone does under it.
    private func homeTurned() {
        turnUpright()
        surface.fillsView = true
        if turn.asked.isWide != surface.bounds.size.isWide { sendDisplaySize() }
    }

    /// Keeps the last picture until one of the new size is there: in a window that has not turned it would be squeezed.
    private func turnWithPicture(_ size: CGSize) {
        turnWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.turnNow() }
        turnWork = work
        let waits = surface.frames.freeze(until: size) { [weak self] in
            Task { @MainActor in if let self, self.turn.asked == size { self.turnWork?.perform() } }
        }
        if waits { DispatchQueue.main.asyncAfter(deadline: .now() + Self.pictureLimit, execute: work) } else { work.perform() }
    }

    private func turnNow() {
        turnWork?.cancel()
        turnWork = nil
        guard !closing else { return }
        turnWindow(showing: surface.frames.frozen.flatMap { CVPixelBufferGetIOSurface($0)?.takeUnretainedValue() })
    }

    /// The app reached the window and wants it on its side.
    func turnAfterOpening() {
        guard turn.waits else { return }
        turn.waits = false
        turnWindow(showing: surface.frames.shown.flatMap { CVPixelBufferGetIOSurface($0)?.takeUnretainedValue() })
    }

    /// `card`: the start of an app, which turns as soon as it fills the window.
    func turn(openingCard card: AppCard) {
        turn.waits = false
        let start = card.drawing()
        stage?.clear()
        appIsThere()
        turnWindow(showing: start)
    }

    // MARK: - The window

    /// `contents`: what the phone showed before. `place`: where in the window it was.
    private func turnWindow(showing contents: Any?, at place: CGRect? = nil, next: (() -> CGImage?)? = nil) {
        shutDrawer()
        let start = side
        endTurnPanel()
        if let upright = turn.upright { giveBack(upright) } else { layOnSide() }
        let isHome = next != nil, isStill = surface.reducesMotion()
        surface.releasePicture()
        surface.frames.thaw(isBlurred: !isHome && !isStill)
        // An app that draws nothing more tells no end of its movement.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.blurLimit) { [weak self] in
            self?.surface.releasePicture()
        }
        guard window.isVisible, window.occlusionState.contains(.visible), !isStill else { return }
        let panel = TurnPanel(from: start, showing: contents, at: place)
        panel.next.contents = next.map { $0() } ?? surface.frames.blurredPicture
        turnPanel = panel
        window.addChildWindow(panel, ordered: .above)
        window.alphaValue = 0
        shadow?.alphaValue = 0
        panel.turn(to: side) { [weak self, weak panel] in
            // A newer turn has its own.
            if let self, let panel, turnPanel === panel { endTurnPanel() }
        }
    }

    private var side: TurnPanel.Side {
        TurnPanel.Side(picture: window.convertToScreen(chrome.convert(chrome.picture.frame, to: nil)), corner: chrome.phoneCorner)
    }

    func endTurnPanel() {
        guard let panel = turnPanel else { return }
        turnPanel = nil
        window.alphaValue = 1
        window.removeChildWindow(panel)
        panel.close()
        if isMain { placeShadow() }
    }

    private func layOnSide() {
        let (frame, zoom) = (window.frame, scale.zoom)
        let new = DisplayTurn.turn(chrome.edges.picture(in: frame.size), zoom: zoom, in: chrome.edges.picture(in: screenFrame.size))
        let turned = ChromeLayout.place(chrome.edges.window(for: new.picture), around: frame, on: screenFrame)
        turn.upright = DisplayTurn.Upright(frame: frame, zoom: zoom, turned: turned)
        setTurned(turned, zoom: new.zoom)
    }

    private func giveBack(_ upright: DisplayTurn.Upright) {
        let place = uprightPlace(upright)
        turn.upright = nil
        setTurned(place.frame, zoom: place.zoom)
    }

    /// The user's frame, or the present one on its side when the user has changed it since.
    func uprightPlace(_ upright: DisplayTurn.Upright) -> WindowPlace {
        let frame = window.frame
        if frame == upright.turned { return WindowPlace(frame: upright.frame, zoom: upright.zoom) }
        if frame.size == upright.turned.size {
            return WindowPlace(frame: ChromeLayout.place(upright.frame.size, around: frame, on: screenFrame), zoom: upright.zoom)
        }
        let new = DisplayTurn.turn(chrome.edges.picture(in: frame.size), zoom: scale.zoom, in: chrome.edges.picture(in: screenFrame.size))
        return WindowPlace(frame: ChromeLayout.place(chrome.edges.window(for: new.picture), around: frame, on: screenFrame), zoom: new.zoom)
    }

    /// The display has this shape already, so the phone hears nothing of it.
    private func setTurned(_ frame: CGRect, zoom: CGFloat) {
        isTurning = true
        scale.zoom = zoom
        let least = CGSize(width: ChromeLayout.minWidth, height: 360)
        window.contentMinSize = chrome.edges.window(for: isWindowTurned ? least.turned : least)
        window.setFrame(frame, display: true)
        chrome.layoutSubtreeIfNeeded()
        if isMain { placeCorner() }
        isTurning = false
    }

    // MARK: - Back

    /// Without a word to the phone and without motion: a new session starts, or something covers the window.
    func turnUpright() {
        turn.waits = false
        turnWork?.cancel()
        turnWork = nil
        endTurnPanel()
        surface.frames.thaw()
        guard let upright = turn.upright else { return }
        // In full screen macOS gives the window its old frame back at the end.
        guard !chrome.isFullScreen else { return }
        shutDrawer()
        giveBack(upright)
        expectUpright()
    }

    /// The app on its side goes Home: the phone turns back and shows Home, in one movement.
    func turnHome(_ card: AppCard?) {
        guard let macHome, let stage else { return }
        let place = (card ?? stage.card)?.place.rect
        let picture = screen.isHidden ? nil : surface.frames.shown
        endLaunch()
        stage.clear()
        macHome.takeBack()
        macHome.resetOverlays()
        macHome.setCover(0)
        turnWindow(showing: picture.flatMap { CVPixelBufferGetIOSurface($0)?.takeUnretainedValue() }, at: place) {
            macHome.layoutSubtreeIfNeeded()
            return macHome.drawing(scale: 2)
        }
        expectUpright()
    }

    private func expectUpright() {
        guard let display = displaySize else { return }
        turn.asked = display
        // An app that ends does not always turn the display back.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.returnLimit) { [weak self] in
            guard let self, !closing, isOnMacHome, status == .live || status == .weak, turn.asked == display,
                  surface.videoSize != .zero, surface.videoSize.isWide != display.isWide else { return }
            sendDisplaySize()
        }
    }

    /// The size that the window wants for the display, in pixels.
    var displaySize: CGSize? {
        guard case .desk(let width, let height, _) = currentMode else { return nil }
        return CGSize(width: width, height: height)
    }
}
