import AppKit
import MirrorRenderer

/// The way Home: the bar at the bottom takes the app along, the app shrinks away, and a blurred picture of Home
/// stands there until the phone shows the real one.
extension MirrorWindowController {
    private static let leaveTime = 0.22
    /// Mirror Home opens in about 70 ms. After this the picture comes back whatever it shows.
    private static let longestWait = 1.0
    /// The same, from when the phone says that Home is in front.
    private static let lastPictures = 0.4

    // MARK: - The bar at the bottom

    func homeBar(_ gesture: HomeBarView.Gesture) {
        if homeFinger != nil || screen.isHome, screen.away == nil, dragOnHome(gesture) { return }
        switch gesture {
        case .moved(let offset):
            guard !surface.reducesMotion(), screen.away == nil else { return }
            isAppMoved = true
            showWall(true)
            let place = HomeDrag.place(offset, in: surface.bounds.size)
            moveApp(place.scale, place.move)
        case .ended(.nothing): returnApp()
        case .rested:
            returnApp()
            toggleSwitcher()
        case .ended(.home):
            send(.home)
        }
    }

    /// On Home there is no app to take along. The drag is a finger on the phone, and pulls up the app list.
    /// False for a click.
    private func dragOnHome(_ gesture: HomeBarView.Gesture) -> Bool {
        guard let bar = overlay?.homeBar else { return false }
        let start = bar.convert(CGPoint(x: bar.bounds.midX, y: bar.bounds.midY), to: nil)
        func move(to offset: CGVector) {
            let last = homeFinger ?? .zero
            homeFinger = offset
            // Upwards is negative here, as for a scroll.
            surface.scroll(.changed, at: start, by: CGVector(dx: 0, dy: last.dy - offset.dy))
        }
        switch gesture {
        case .moved(let offset):
            guard !isLeaving else { return true }
            if homeFinger == nil { surface.scroll(.began, at: start, by: .zero) }
            move(to: offset)
        case .ended:
            guard homeFinger != nil else { return false }
            homeFinger = nil
            surface.scroll(.ended, at: start, by: .zero)
        case .rested:
            // Back down first, so that the list does not stay open under the switcher.
            if homeFinger != nil {
                move(to: .zero)
                surface.scroll(.ended, at: start, by: .zero)
                homeFinger = nil
            }
            toggleSwitcher()
        }
        return true
    }

    // MARK: - The app under the hand

    private func moveApp(_ scale: CGFloat, _ move: CGVector) {
        guard let layer = surface.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DScale(CATransform3DMakeTranslation(move.dx, move.dy, 0), scale, scale, 1)
        layer.cornerRadius = scale == 1 ? 0 : chrome.phoneCorner / scale
        layer.masksToBounds = true
        CATransaction.commit()
    }

    /// The hand let go too early: the app goes back to its place.
    private func returnApp() {
        guard isAppMoved, !isLeaving, let layer = surface.layer else { return }
        let spring = CASpringAnimation(perceptualDuration: 0.3, bounce: 0.1)
        spring.keyPath = "transform"
        spring.fromValue = layer.presentation()?.transform ?? layer.transform
        spring.toValue = CATransform3DIdentity
        spring.duration = spring.settlingDuration
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isAppMoved, !self.isLeaving else { return }
                self.showWall(false)
            }
        }
        isAppMoved = false
        moveApp(1, .zero)
        layer.add(spring, forKey: "return")
        CATransaction.commit()
    }

    // MARK: - Home

    /// The user asked for Home. The app gets small and fades over the blurred Home.
    func leaveForHome() {
        forgetAway()
        guard !isLeaving else { return }
        let hasApp = screen.front.map { $0.task != 0 } ?? false
        let isSeen = hasPicture && !surface.isHidden && switcher?.model.state != .open
        guard hasApp, isSeen, !surface.reducesMotion(), homeCover != nil, let layer = surface.layer else { return returnApp() }
        isLeaving = true
        surface.leaveApp()
        showWall(true)
        layer.removeAnimation(forKey: "return")
        if !isAppMoved { layer.cornerRadius = chrome.phoneCorner }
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
        CATransaction.setCompletionBlock { [weak self] in MainActor.assumeIsolated { self?.appIsGone() } }
        layer.masksToBounds = true
        layer.transform = end
        layer.opacity = 0
        layer.add(shrink, forKey: "leave")
        layer.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    /// The picture is back in its place, behind the same blurred Home as the wall.
    private func appIsGone() {
        guard isLeaving else { return }
        isLeaving = false
        isAppMoved = false
        awaitHome()
        moveApp(1, .zero)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.layer?.opacity = 1
        CATransaction.commit()
        showWall(false)
    }

    /// The app ended while something else covers it.
    func coverUntilHome() {
        guard isMain, hasPicture, !screen.isHome, !isLeaving else { return }
        surface.leaveApp()
        awaitHome()
    }

    private func awaitHome() {
        guard let homeCover else { return }
        surface.awaitHome(behind: homeCover, like: watch?.home.last)
        stopAwaiting(after: screen.isHome ? Self.lastPictures : Self.longestWait)
    }

    /// The phone says that Home is in front. Its picture may still be on the way.
    func homeCame() {
        if homeLimit != nil { stopAwaiting(after: Self.lastPictures) }
    }

    private func stopAwaiting(after time: Double) {
        homeLimit?.cancel()
        let limit = DispatchWorkItem { [weak self] in
            self?.homeLimit = nil
            self?.surface.stopAwaitingHome()
        }
        homeLimit = limit
        DispatchQueue.main.asyncAfter(deadline: .now() + time, execute: limit)
    }

    /// Home as it was, or the wallpaper before the first time.
    private var homeCover: CGImage? { watch?.home.last?.blurred ?? connect?.waves.backdrop?.image }

    private func showWall(_ isShown: Bool) {
        guard wall.isHidden == isShown else { return }
        if isShown { wall.layer?.contents = homeCover }
        wall.isHidden = !isShown
    }
}
