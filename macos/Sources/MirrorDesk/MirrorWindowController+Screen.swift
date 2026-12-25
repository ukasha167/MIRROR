import AppKit
import MirrorLink
import MirrorRenderer

/// The Mac's own parts over the phone's picture, in the Dock app's window. `Screen/` holds the views, and
/// `ScreenState` what is known.
extension MirrorWindowController {
    /// Mirror Home opens in about 70 ms. After this the picture comes back whatever it shows.
    private static let homeLimit = 0.6
    private static let leaveTime = 0.22

    func prepareScreen() {
        guard let overlay else { return }
        wall.wantsLayer = true
        wall.layer?.contentsGravity = .resizeAspectFill
        wall.isHidden = true
        overlay.isHidden = true
        pin(overlay, in: chrome.picture, .above)
        pin(wall, in: chrome.picture, .below)
        overlay.onBack = { [weak self] in self?.send(.back) }
        overlay.onOpenOnPhone = { [weak self] in self?.openFrontOnPhone() }
        overlay.homeBar.onScroll = { [weak self] in self?.surface.scrollWheel(with: $0) }
        overlay.homeBar.onGesture = { [weak self] in self?.homeBar($0) }
        surface.onBackSwipe = { [weak self] in self?.backSwipe($0) }
    }

    /// Right over or under the picture.
    private func pin(_ view: NSView, in parent: NSView, _ place: NSWindow.OrderingMode) {
        pin(view, in: parent)
        parent.addSubview(view, positioned: place, relativeTo: surface)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: parent.leadingAnchor), view.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            view.topAnchor.constraint(equalTo: parent.topAnchor), view.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
        ])
    }

    /// The bars belong to the picture and go with it.
    func showScreen(_ isShown: Bool) {
        overlay?.isHidden = !isShown
        runClock()
    }

    func runClock() {
        guard let overlay else { return }
        overlay.statusBar.run(!overlay.isHidden && window.occlusionState.contains(.visible))
    }

    func placeScreen() {
        overlay?.zoom = scale.zoom
        overlay?.corner = chrome.phoneCorner
    }

    // MARK: - News

    /// A new session: the phone tells everything again.
    func forgetScreen() {
        screen = ScreenState()
        watch?.reset()
        showState()
    }

    func received(_ news: LinkSession.ScreenNews) {
        if case .front(let front) = news { appChanged(front) }
        switch news {
        case .back(let answer) where answer.outcome != .done: onStatus?("The phone did not go back: \(answer.detail)")
        case .openedOnPhone(let answer) where answer.outcome != .done: onStatus?("The app stays here: \(answer.detail)")
        default: break
        }
        guard isMain else { return }
        ask(screen.received(news))
        showState()
        if screen.isHome { homeCame() }
    }

    func seen(_ glance: PictureGlance) {
        guard !closing else { return }
        ask(screen.seen(glance))
        showState()
    }

    func barsAreMissing() {
        screen.hasNoBars()
        showState()
    }

    /// The app comes back after a break and in a window that opens again, whoever opened it.
    private func appChanged(_ front: FrontApp) {
        guard soloApp == nil, usesHome else { return }
        lastApp = front.task == 0 ? nil : front.app
    }

    private func ask(_ request: ScreenRequest?) { if let request { session.ask(request) } }

    private func showState() {
        overlay?.show(screen)
        surface.takesBackSwipes = isMain && screen.takesBackSwipes
    }

    func learned(_ bars: PhoneBars) {
        guard let overlay, overlay.bars != bars else { return }
        overlay.bars = bars
        if status == .live || status == .weak { askForBars() }
    }

    /// The apps keep space for the bars. The number of pixels follows the display's density.
    func askForBars() {
        guard let overlay, case .desk(_, _, let dpi) = currentMode else { return }
        session.ask(.reserveBars(overlay.bars.request(dpi: dpi)))
    }

    private func openFrontOnPhone() {
        guard let task = screen.front?.task, task != 0 else { return }
        session.ask(.openOnPhone(OpenOnPhone(task: task)))
        // What was under it may be nothing.
        lastApp = nil
        showHome()
    }

    // MARK: - Back

    func backSwipe(_ swipe: BackSwipe) {
        switch swipe {
        case .moved(let fromLeft, let distance, let y):
            guard overlay?.arrow.follow(fromLeft: fromLeft, distance: distance, y: y) == true else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        case .ended(let goesBack):
            overlay?.arrow.leave()
            if goesBack { send(.back) }
        }
    }

    // MARK: - The bar at the bottom

    func homeBar(_ gesture: HomeBarView.Gesture) {
        switch gesture {
        case .moved(let offset):
            guard !surface.reducesMotion() else { return }
            isAppMoved = true
            showWall(true)
            let place = HomeDrag.place(offset, in: surface.bounds.size)
            moveApp(place.scale, place.move)
        case .ended(.nothing): returnApp()
        case .rested:
            returnApp()
            toggleSwitcher()
        case .ended(.home):
            guard isAppMoved else { return send(.home) }
            leaveApp()
            send(.home)
        }
    }

    private func moveApp(_ scale: CGFloat, _ move: CGVector) {
        guard let layer = surface.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DScale(CATransform3DMakeTranslation(move.dx, move.dy, 0), scale, scale, 1)
        layer.cornerRadius = chrome.phoneCorner / scale
        layer.masksToBounds = true
        CATransaction.commit()
    }

    /// The hand let go too early: the app goes back to its place.
    private func returnApp() {
        guard isAppMoved, let layer = surface.layer else { return }
        let spring = CASpringAnimation(perceptualDuration: 0.3, bounce: 0.1)
        spring.keyPath = "transform"
        spring.fromValue = layer.presentation()?.transform ?? layer.transform
        spring.toValue = CATransform3DIdentity
        spring.duration = spring.settlingDuration
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in MainActor.assumeIsolated { if self?.isAppMoved == false { self?.showWall(false) } } }
        isAppMoved = false
        moveApp(1, .zero)
        layer.cornerRadius = 0
        layer.add(spring, forKey: "return")
        CATransaction.commit()
    }

    /// The app gets small and fades. Home comes out of the blur once the phone has opened it.
    private func leaveApp() {
        guard let layer = surface.layer else { return }
        leaving = Leaving()
        let (small, seen) = (CGFloat(0.3), layer.presentation()?.transform ?? layer.transform)
        let size = surface.bounds.size
        let end = CATransform3DScale(CATransform3DMakeTranslation(size.width * (1 - small) / 2, size.height * 0.45, 0), small, small, 1)
        let shrink = CABasicAnimation(keyPath: "transform")
        (shrink.fromValue, shrink.toValue) = (seen, end)
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue) = (1, 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setAnimationDuration(Self.leaveTime)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                self?.leaving?.isGone = true
                self?.showHomeIfReady()
            }
        }
        layer.transform = end
        layer.opacity = 0
        layer.add(shrink, forKey: "leave")
        layer.add(fade, forKey: "fade")
        CATransaction.commit()
        let limit = DispatchWorkItem { [weak self] in
            self?.leaving = Leaving(isGone: true, isHome: true)
            self?.showHomeIfReady()
        }
        leaving?.limit = limit
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.homeLimit, execute: limit)
    }

    private func homeCame() {
        leaving?.isHome = true
        showHomeIfReady()
    }

    private func showHomeIfReady() {
        guard let leaving, leaving.isGone, leaving.isHome, let layer = surface.layer else { return }
        leaving.limit?.cancel()
        self.leaving = nil
        isAppMoved = false
        moveApp(1, .zero)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.cornerRadius = 0
        layer.opacity = 1
        CATransaction.commit()
        showWall(false)
        surface.sharpenPicture()
    }

    private func showWall(_ isShown: Bool) {
        guard wall.isHidden == isShown else { return }
        if isShown { wall.layer?.contents = connect?.waves.backdrop?.image }
        wall.isHidden = !isShown
    }

    /// An app on its way Home.
    struct Leaving {
        /// It is out of sight.
        var isGone = false
        /// Home is in front on the phone.
        var isHome = false
        var limit: DispatchWorkItem?
    }
}
