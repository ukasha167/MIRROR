import AppKit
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
        pin(connect, in: chrome.picture)
        chrome.isClear = true
        surface.isHidden = true
        window.contentMinSize = chrome.edges.window(for: CGSize(width: ChromeLayout.minWidth, height: 360))
    }

    /// Puts the window on screen at once, at its last place or in the middle.
    func showMain(at place: WindowPlace?) {
        if let place {
            scale.zoom = place.zoom
            window.setFrame(place.frame, display: false)
        } else {
            sizeDeskWindow()
            window.center()
        }
        placeCorner()
        chrome.layoutSubtreeIfNeeded()
        grow()
        window.makeKeyAndOrderFront(nil)
        if let shadow { window.addChildWindow(shadow, ordered: .below) }
        placeShadow()
        NSApp?.activate()
    }

    /// The window comes up from the Dock's side of the screen.
    private func grow() {
        guard let layer = chrome.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue, fade.duration) = (0, 1, 0.15)
        layer.add(fade, forKey: "open")
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let spring = CASpringAnimation(perceptualDuration: 0.45, bounce: 0.15)
        spring.keyPath = "transform"
        // AppKit's layers grow from their lower left corner.
        let start = 0.88
        spring.fromValue = CATransform3DScale(CATransform3DMakeTranslation(chrome.bounds.width * (1 - start) / 2, 0, 0), start, start, 1)
        spring.toValue = CATransform3DIdentity
        spring.duration = spring.settlingDuration
        layer.add(spring, forKey: "grow")
    }

    func keepToolbar(_ keeps: Bool) {
        keepsToolbar = keeps
        chrome.reveal.set(.always, keeps && !chrome.isFullScreen)
    }

    var place: WindowPlace? {
        window.styleMask.contains(.fullScreen) ? nil : WindowPlace(frame: window.frame, zoom: scale.zoom)
    }

    // MARK: - The phone

    /// The phone told its size or its corners. `resizes`: the user has not chosen a size yet.
    func phoneLearned(name: String?, size: CGSize?, corner: CGFloat?, resizes: Bool) {
        if let name { window.title = name }
        phoneCorner = corner
        if let size, size != phoneSize, size.width > 0, size.height > 0 {
            phoneSize = size
            if resizes, !chrome.isFullScreen { returnToPhoneShape() }
        }
        placeCorner()
    }

    private func returnToPhoneShape() { perform(.phoneSize) }

    func placeCorner() {
        chrome.phoneCorner = phoneCorner.map { ($0 * scale.zoom).rounded() } ?? ChromeLayout.corner
        placeShadow()
    }

    func placeShadow() {
        guard let shadow else { return }
        let isWanted = window.isVisible && !chrome.isFullScreen
        shadow.alphaValue = isWanted ? 1 : 0
        if isWanted { shadow.follow(window.convertToScreen(chrome.convert(chrome.picture.frame, to: nil)), corner: chrome.phoneCorner) }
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
            surface.releasePicture()
            onSession(hasPicture ? .live : .opened)
        case .reconnecting:
            let work = DispatchWorkItem { [weak self] in self?.surface.holdPicture() }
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
        surface.sharpenPicture()
        // The picture may be faster than the news that the session is open.
        if status == .live || status == .weak { onSession(.live) }
    }

    /// Nil: only the picture.
    func show(_ screen: ConnectScreen?) {
        guard let connect, !closing else { return }
        let isOverPicture = screen == nil || screen?.background == .picture
        surface.isHidden = !isOverPicture
        chrome.isClear = !isOverPicture
        connect.show(screen)
        if screen != nil {
            if window.firstResponder === surface { window.makeFirstResponder(nil) }
        } else if window.firstResponder === window {
            window.makeFirstResponder(surface)
        }
    }

    func mainClosed() {
        blurWork?.cancel()
        connect?.waves.move(0)
        connect?.waves.setInView(false)
        if let shadow {
            window.removeChildWindow(shadow)
            shadow.close()
        }
    }

    public func windowDidChangeOcclusionState(_ notification: Notification) {
        connect?.waves.setInView(window.occlusionState.contains(.visible))
    }
}

/// Tells the main thread about the first picture of a session. Pictures come on the decoder's thread, up to
/// 120 times a second, so all others cost one lock.
final class FirstPicture: Sendable {
    private let isWaiting = OSAllocatedUnfairLock(initialState: false)
    private let onFirst: @MainActor @Sendable () -> Void

    init(onFirst: @escaping @MainActor @Sendable () -> Void) { self.onFirst = onFirst }

    func wait() { isWaiting.withLock { $0 = true } }

    func came() {
        let isFirst = isWaiting.withLock { waiting in
            defer { waiting = false }
            return waiting
        }
        if isFirst { Task { @MainActor [onFirst] in onFirst() } }
    }
}
