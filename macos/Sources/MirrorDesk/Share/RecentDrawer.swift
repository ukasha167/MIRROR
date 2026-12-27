import AppKit

/// How the drawer of the recent files moves. The window is made wider once, by clear space, and only the sheet in it
/// grows on each frame, because a window that changes its size on each frame stutters.
@MainActor
final class RecentDrawer {
    /// Clear space for the swing over the end.
    static let slack: CGFloat = 24

    let grid: RecentGrid
    /// 0: shut. 1: open.
    var share = Spring(0, response: 0.42, damping: 0.8)
    let clock: MotionClock
    var isOpen: Bool { share.target == 1 }
    /// How far the window goes to the left to make room, and where that has brought it. Nil: the user has moved it since.
    var shift: CGFloat = 0
    var lastX: CGFloat?
    var startX: CGFloat = 0

    init(_ center: ShareCenter, in chrome: ChromeView) {
        grid = RecentGrid(center)
        clock = MotionClock(chrome)
    }

    static let most = DrawerView.width + slack

    /// How far a window has to go to the left for an open drawer. Nil: there is no room for both.
    static func shift(of window: CGRect, on screen: CGRect) -> CGFloat? {
        let shift = max(0, window.maxX + DrawerView.width - screen.maxX)
        return window.minX - shift >= screen.minX || shift == 0 ? shift : nil
    }
}

extension MirrorWindowController {
    /// False: there is no room, or the window has no sheet.
    func openDrawer(_ center: ShareCenter) -> Bool {
        guard isMain, !chrome.isFullScreen, turnPanel == nil else { return false }
        let drawer = self.drawer ?? RecentDrawer(center, in: chrome)
        self.drawer = drawer
        if chrome.edges.drawer == 0 {
            guard let shift = RecentDrawer.shift(of: window.frame, on: screenFrame) else { return false }
            (drawer.shift, drawer.startX, drawer.lastX) = (shift, window.frame.minX, window.frame.minX)
            reserve(RecentDrawer.most)
        }
        chrome.drawer.show(drawer.grid.view)
        drawer.grid.isShown = true
        drawer.grid.load()
        chrome.reveal.set(.shelf, true)
        moveDrawer(to: 1)
        drawer.grid.onLeave = { [weak self] in
            self?.closeDrawer()
            return true
        }
        // A click leaves the keyboard with the phone.
        if NSApp?.currentEvent?.type == .keyDown { drawer.grid.focus() }
        return true
    }

    func closeDrawer() {
        guard drawer?.isOpen == true else { return }
        drawer?.grid.isShown = false
        if (window.firstResponder as? NSView)?.isDescendant(of: chrome.drawer) == true { focusPicture() }
        moveDrawer(to: 0)
    }

    /// At once, for a window that turns, fills the screen or goes away.
    func shutDrawer() {
        guard let drawer, chrome.edges.drawer > 0 else { return }
        drawer.grid.isShown = false
        drawer.clock.stop()
        drawer.share.set(0)
        followDrawer()
        drawerIsShut()
    }

    private func moveDrawer(to end: CGFloat) {
        guard let drawer else { return }
        // It swings a little when it opens, and shuts without a swing: behind the phone nobody would see it.
        drawer.share.aim(end, response: end == 1 ? 0.42 : 0.34, damping: end == 1 ? 0.8 : 1)
        if surface.reducesMotion() { drawer.share.set(end) }
        drawer.clock.onStep = { [weak self] time in self?.stepDrawer(time) ?? false }
        drawer.clock.run()
    }

    private func stepDrawer(_ time: CGFloat) -> Bool {
        guard let drawer else { return false }
        drawer.share.step(time)
        let rests = drawer.share.settle(within: 0.001)
        followDrawer()
        if rests, !drawer.isOpen { drawerIsShut() }
        return !rests
    }

    private func followDrawer() {
        guard let drawer else { return }
        let share = drawer.share.value
        chrome.drawerShown = min(max(0, share * DrawerView.width), RecentDrawer.most)
        defer { placeShadow() }
        guard drawer.shift > 0, let last = drawer.lastX else { return }
        let frame = window.frame
        // Where the user has put it, it stays.
        guard abs(frame.minX - last) < 1 else { return drawer.lastX = nil }
        let x = (drawer.startX - drawer.shift * min(max(share, 0), 1)).rounded()
        window.setFrameOrigin(CGPoint(x: x, y: frame.minY))
        drawer.lastX = x
    }

    private func drawerIsShut() {
        chrome.drawer.show(nil)
        reserve(0)
        chrome.reveal.set(.shelf, false)
    }

    /// The picture keeps its size and its place, so the phone hears nothing of it.
    private func reserve(_ space: CGFloat) {
        let picture = chrome.edges.picture(in: window.frame.size), least = chrome.edges.picture(in: window.contentMinSize)
        chrome.edges.drawer = space
        let wasTurning = isTurning
        isTurning = true
        window.contentMinSize = chrome.edges.window(for: least)
        window.setFrame(CGRect(origin: window.frame.origin, size: chrome.edges.window(for: picture)), display: true)
        isTurning = wasTurning
    }
}
