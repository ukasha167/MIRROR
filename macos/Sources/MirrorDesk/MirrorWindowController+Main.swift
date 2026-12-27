import AppKit
import CoreVideo
import MirrorLink
import MirrorRenderer
import os

/// The one window of the Dock app. It is on screen before the phone answers, and shows the connect screen
/// until the first picture. `DockController` decides when a session starts.
extension MirrorWindowController {
    /// A short break shows nothing. Then the last picture blurs.
    private static let blurAfter = 0.3

    func prepareMain() {
        guard let connect else { return }
        prepareMacHome()
        prepareScreen()
        pin(connect, in: chrome.picture)
        chrome.isClear = true
        surface.isHidden = true
        connect.onCovered = { [weak self] in self?.hidePicture() }
        window.contentMinSize = chrome.edges.window(for: CGSize(width: ChromeLayout.minWidth, height: 360))
    }

    /// Puts the window on screen at once, at its last place or in the middle.
    func showMain(at place: WindowPlace?, from origin: Origin = .dock) {
        if let place {
            scale.zoom = place.zoom
            window.setFrame(place.frame, display: false)
        } else {
            sizeDeskWindow()
            window.center()
        }
        placeCorner()
        chrome.layoutSubtreeIfNeeded()
        grow(from: origin)
        window.makeKeyAndOrderFront(nil)
        if let shadow { window.addChildWindow(shadow, ordered: .below) }
        placeShadow()
        NSApp?.activate()
    }

    /// What the user clicked to open the window.
    enum Origin {
        case dock, menuBar

        /// The point of the window that stays in place while it grows, 0 to 1 from its lower left corner. The Dock takes a
        /// part of the screen away on its own side.
        func anchor(of screen: CGRect, usable: CGRect) -> CGPoint {
            if self == .menuBar { return CGPoint(x: 0.5, y: 1) }
            if usable.minX > screen.minX { return CGPoint(x: 0, y: 0.5) }
            if usable.maxX < screen.maxX { return CGPoint(x: 1, y: 0.5) }
            return CGPoint(x: 0.5, y: 0)
        }
    }

    /// The window comes from the Dock or the menu bar.
    private func grow(from origin: Origin) {
        guard let layer = chrome.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue, fade.duration) = (0, 1, 0.15)
        layer.add(fade, forKey: "open")
        guard !MotionSettings.reducesMotion else { return }
        let spring = CASpringAnimation(perceptualDuration: 0.45, bounce: 0.15)
        spring.keyPath = "transform"
        // AppKit's layers grow from their lower left corner.
        let start = 0.88, screen = window.screen ?? NSScreen.main, size = chrome.bounds.size
        let anchor = origin.anchor(of: screen?.frame ?? .zero, usable: screen?.visibleFrame ?? .zero)
        spring.fromValue = CATransform3DScale(
            CATransform3DMakeTranslation(size.width * (1 - start) * anchor.x, size.height * (1 - start) * anchor.y, 0), start, start, 1)
        spring.toValue = CATransform3DIdentity
        spring.duration = spring.settlingDuration
        layer.add(spring, forKey: "grow")
    }

    func keepToolbar(_ keeps: Bool) {
        keepsToolbar = keeps
        chrome.reveal.set(.always, keeps && !chrome.isFullScreen)
    }

    var place: WindowPlace? {
        if window.styleMask.contains(.fullScreen) { return nil }
        // An app on its side is no choice of the user.
        return turn.upright.map(uprightPlace) ?? WindowPlace(frame: window.frame, zoom: scale.zoom)
    }

    // MARK: - The phone

    /// The phone told its size or where its camera is. `resizes`: the user has not chosen a size yet.
    func phoneLearned(name: String?, size: CGSize?, dpi: Double? = nil, hole: PhoneLook.Hole? = nil, resizes: Bool) {
        if let name { window.title = name }
        learned(PhoneBars(hole: hole))
        if let dpi = dpi.map({ CGFloat($0) }), scale.phoneDpi != dpi {
            scale.phoneDpi = dpi
            // The display of a session that runs already.
            if status == .live || status == .weak { deskWindowResized() }
        }
        if let size, size != phoneSize, size.width > 0, size.height > 0 {
            phoneSize = size
            if resizes, !chrome.isFullScreen { returnToPhoneShape() }
        }
        placeCorner()
    }

    private func returnToPhoneShape() { perform(.phoneSize) }

    func placeCorner() {
        chrome.phoneCorner = (IPhoneShape.corner * scale.zoom).rounded()
        placeScreen()
        placeShadow()
    }

    func placeShadow() {
        guard let shadow else { return }
        let isWanted = window.isVisible && !chrome.isFullScreen
        shadow.alphaValue = isWanted ? 1 : 0
        guard isWanted else { return }
        var phone = window.convertToScreen(chrome.convert(chrome.picture.frame, to: nil))
        phone.size.width += chrome.drawerShown
        shadow.follow(phone, corner: chrome.phoneCorner, room: chrome.edges.drawer - chrome.drawerShown)
    }

    // MARK: - The session

    /// Ends the session and keeps the window. Nothing starts another one by itself.
    func endSession() {
        guard status != .lost else { return }
        retryTask?.cancel()
        switcher?.model.close()
        session.stop()
        status = .lost
    }

    func showMainStatus() {
        window.subtitle = status.subtitle
        showNotice()
        blurWork?.cancel()
        switch status {
        case .connecting:
            hasPicture = false
            onSession(.starting)
        case .live, .weak:
            // Before the first picture there is only the last one of an older session, behind the connect screen.
            if hasPicture {
                surface.releasePicture(isBack: true)
                macHome?.veilDown(isBack: true)
            }
            onSession(hasPicture ? .live : .opened)
        case .reconnecting:
            let work = DispatchWorkItem { [weak self] in
                self?.surface.holdPicture(isLost: true)
                self?.macHome?.veilUp(isLost: true)
            }
            blurWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.blurAfter, execute: work)
            onSession(.broken)
        case .lost:
            onSession(.none)
        }
    }

    func firstPictureCame() {
        guard !closing, !hasPicture, status != .lost else { return }
        hasPicture = true
        coverChanged()
        // The picture may be faster than the news that the session is open.
        if status == .live || status == .weak { onSession(.live) }
    }

    /// Nil: only the picture.
    func show(_ screen: ConnectScreen?) {
        guard let connect, !closing else { return }
        let covered = connect.covers || surface.isHidden && macHome?.isHidden != false
        if screen == nil || screen?.background == .picture {
            surface.isHidden = isMacHomeActive && homeScene != .app
            if isMacHomeActive { macHome?.isHidden = homeScene == .app }
            chrome.isClear = false
            showScreen(true)
            // It may have come long ago, behind "Ready".
            if covered, hasPicture {
                surface.sharpenPicture()
                macHome?.veilDown(fromBlur: true)
            }
        } else if !covered {
            // It blurs, and the connect screen comes in over it. `hidePicture` is the end of that.
            surface.holdPicture()
            macHome?.veilUp()
        }
        connect.show(screen)
        if screen != nil {
            closeDrawer()
            closeQuickSettings()
        }
        if screen != nil {
            if window.firstResponder === surface || (window.firstResponder as? NSView)?.isDescendant(of: chrome.picture) == true {
                window.makeFirstResponder(nil)
            }
        } else if window.firstResponder === window {
            focusPicture()
        }
        if isMacHomeActive { showState() }
    }

    /// The phone's, behind the connect screen and on the Mac's own Home.
    func setWallpaper(_ picture: CGImage?) {
        connect?.setWallpaper(picture)
        macHome?.setWallpaper(picture)
        showState()
    }

    private func hidePicture() {
        surface.isHidden = true
        macHome?.isHidden = true
        stage?.clear()
        chrome.isClear = true
        showScreen(false)
    }

    func mainClosed() {
        blurWork?.cancel()
        connect?.waves.move(0)
        connect?.waves.setInView(false)
        overlay?.statusBar.run(false)
        if let shadow {
            window.removeChildWindow(shadow)
            shadow.close()
        }
    }
}

/// Tells the main thread about the first picture of a session that shows something. Pictures come on the
/// decoder's thread, up to 120 times a second, so all others cost one lock.
final class FirstPicture: Sendable {
    private struct State {
        var isWaiting = false
        /// Counts the sessions, so that the limit of an older one does not end the wait of the next.
        var session = 0
        var hasLimit = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let limit: Duration
    private let onFirst: @MainActor @Sendable () -> Void

    /// `limit`: an app may really be black, so an empty picture counts after this time.
    init(limit: Duration = .milliseconds(500), onFirst: @escaping @MainActor @Sendable () -> Void) {
        (self.limit, self.onFirst) = (limit, onFirst)
    }

    func wait() { state.withLock { $0 = State(isWaiting: true, session: $0.session + 1) } }

    func came(_ picture: CVPixelBuffer) {
        guard state.withLock({ $0.isWaiting }) else { return }
        guard PictureSample(picture)?.isEmpty == true else { return finish() }
        let session: Int? = state.withLock {
            guard $0.isWaiting, !$0.hasLimit else { return nil }
            $0.hasLimit = true
            return $0.session
        }
        guard let session else { return }
        Task { [limit] in
            try? await Task.sleep(for: limit)
            finish(session)
        }
    }

    /// Nil: the present session.
    private func finish(_ session: Int? = nil) {
        let isFirst = state.withLock {
            guard $0.isWaiting, session == nil || session == $0.session else { return false }
            $0.isWaiting = false
            return true
        }
        if isFirst { Task { @MainActor [onFirst] in onFirst() } }
    }
}
