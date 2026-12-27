import AppKit
import MirrorRenderer

/// The toolbar, the shortcuts and the size of the window. `Chrome/` holds the views.
extension MirrorWindowController {
    func connectChrome() {
        let toolbar = chrome.toolbar
        toolbar.title = isMain ? "" : window.title
        window.buttons = toolbar.windowButtons
        if !isMain { window.onShortcut = { [weak self] in self?.shortcut($0) ?? false } }
        toolbar.onButton = { [weak self] in self?.send($0) }
        toolbar.onWindowButton = { [weak self] in self?.pressed($0) }
        toolbar.onLeave = { [weak self] in self?.leaveToolbar() }
    }

    private func pressed(_ button: WindowButtons.Kind) {
        switch button {
        case .close: window.close()
        case .minimize: window.miniaturize(nil)
        case .zoom: if chrome.isFullScreen { window.toggleFullScreen(nil) } else { window.zoom(nil) }
        }
    }

    /// The keyboard goes to what covers the picture, or else to the picture and so to the phone.
    private func leaveToolbar() {
        guard connect?.screen == nil else { return }
        let isCovered = switcher?.model.state == .open
        if isCovered { window.makeFirstResponder(switcher) } else { focusPicture() }
    }

    /// "Weak signal" stood in the title bar. The toolbar stays out while there is something to tell.
    /// In full screen it would cover the picture.
    func showNotice() {
        chrome.toolbar.subtitle = status.subtitle
        chrome.reveal.set(.notice, !status.subtitle.isEmpty && !chrome.isFullScreen)
    }

    // MARK: - Shortcuts

    func shortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, let shortcut = WindowShortcut(event, buttons: buttons) else { return false }
        if !event.isARepeat || shortcut.repeats { perform(shortcut) }
        return true
    }

    func perform(_ shortcut: WindowShortcut) {
        onUserActivity()
        switch shortcut {
        case .button(let button): send(button)
        case .search: openSearch()
        case .larger: scale(by: Self.sizeStep)
        case .smaller: scale(by: 1 / Self.sizeStep)
        case .defaultSize: returnToDefaultSize()
        case .phoneSize: returnToPhoneSize()
        case .close: window.close()
        case .minimize: if !chrome.isFullScreen { window.miniaturize(nil) }
        case .fullScreen: window.toggleFullScreen(nil)
        case .toolbar: if chrome.toolbar.hasFocus { leaveToolbar() } else { chrome.toolbar.focus() }
        }
    }

    // MARK: - Size

    /// One step of Cmd-plus.
    private static let sizeStep: CGFloat = 1.15

    var screenFrame: CGRect { findScreen(window) }

    /// The shape that the picture has to keep. Nil in desk mode: there the window sets the display's
    /// size, not the other way round.
    private var shape: CGSize? { isDesk || surface.videoSize == .zero ? nil : surface.videoSize }

    /// A phone fills 85% of the screen. Nil before the first picture.
    private var defaultPictureSize: CGSize? {
        if isDesk { return deskPictureSize }
        guard let shape else { return nil }
        return ChromeLayout.fit(shape, in: CGSize(width: screenFrame.width * 0.85, height: screenFrame.height * 0.85))
    }

    func videoSizeChanged(_ size: CGSize) {
        let isNew = surface.videoSize != size
        surface.videoSize = size
        guard isNew else { return }
        if isPhone { displayChanged(to: size) } else if !isDesk { resize(to: defaultPictureSize) }
    }

    /// On a virtual display the density follows, so the phone's layout stays as it is.
    private func scale(by factor: CGFloat) {
        guard isDesk || shape != nil, !chrome.isFullScreen else { return }
        // A large phone on a small screen may have opened below the least zoom.
        let zooms = min(DisplayScale.zooms.lowerBound, scale.zoom)...max(DisplayScale.zooms.upperBound, scale.zoom)
        let wanted = isDesk ? (scale.zoom * factor).clamped(to: zooms) / scale.zoom : factor
        let old = chrome.edges.picture(in: window.frame.size)
        let new = ChromeLayout.scaled(old, by: wanted, least: chrome.edges.picture(in: window.contentMinSize), screen: screenFrame.size, edges: chrome.edges)
        if isDesk, old.width > 0 { scale.zoom *= new.width / old.width }
        if isMain { placeCorner() }
        keepsLayout = true
        resize(to: new)
        keepsLayout = false
    }

    private func returnToDefaultSize() {
        guard isDesk else { return resize(to: defaultPictureSize) }
        guard !isPhone else { return returnToPhoneSize() }
        setPicture(deskPictureSize, zoom: 1)
    }

    /// The phone's own screen has that shape already.
    private func returnToPhoneSize() {
        guard isDesk else { return resize(to: defaultPictureSize) }
        let dp = isWindowTurned ? phoneSize.turned : phoneSize
        let size = DisplayScale.phonePicture(dp, on: CGSize(width: screenFrame.width, height: screenFrame.height - dockHeight))
        setPicture(CGSize(width: size.width, height: size.height + dockHeight), zoom: size.width / dp.width)
    }

    private func setPicture(_ size: CGSize, zoom: CGFloat) {
        guard !chrome.isFullScreen else { return }
        scale.zoom = zoom
        if isMain { placeCorner() }
        resize(to: size)
        // The window may have this size already, with another zoom.
        deskWindowResized()
    }

    private func resize(to picture: CGSize?) {
        guard let picture, !chrome.isFullScreen else { return }
        window.setFrame(ChromeLayout.place(chrome.edges.window(for: picture), around: window.frame, on: screenFrame), display: true)
    }

    // MARK: - NSWindowDelegate

    public func windowWillStartLiveResize(_ notification: Notification) { dragStart = window.frame.size }
    public func windowDidEndLiveResize(_ notification: Notification) { dragStart = nil }

    public func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard let shape, !chrome.isFullScreen else { return frameSize }
        return ChromeLayout.drag(from: dragStart ?? sender.frame.size, to: frameSize, shape: shape, edges: chrome.edges)
    }

    public func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        guard let shape else { return newFrame }
        let size = chrome.edges.window(for: ChromeLayout.fit(shape, in: chrome.edges.picture(in: newFrame.size)))
        return ChromeLayout.place(size, around: window.frame, on: newFrame)
    }

    public func windowWillEnterFullScreen(_ notification: Notification) {
        shutDrawer()
        shapeBeforeFullScreen = shape
        setFullScreen(true)
    }

    public func windowWillExitFullScreen(_ notification: Notification) { setFullScreen(false) }
    public func windowDidExitFullScreen(_ notification: Notification) { takeNewShape() }

    public func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        setFullScreen(false)
        takeNewShape()
    }

    public func windowDidFailToExitFullScreen(_ window: NSWindow) { setFullScreen(true) }

    /// macOS gives the window its old frame back. That is wrong for a phone that turned in full screen.
    private func takeNewShape() {
        if isOnMacHome { turnUpright() }
        if shape != shapeBeforeFullScreen { resize(to: defaultPictureSize) }
    }

    private func setFullScreen(_ isFullScreen: Bool) {
        if chrome.toolbar.hasFocus { leaveToolbar() }
        chrome.isFullScreen = isFullScreen
        if isMain {
            placeShadow()
            keepToolbar(keepsToolbar)
        }
        showNotice()
    }

    public func windowWillMiniaturize(_ notification: Notification) { chrome.reveal.hideNow() }
    public func windowDidDeminiaturize(_ notification: Notification) { showNotice() }

    public func windowDidResignKey(_ notification: Notification) { if chrome.toolbar.hasFocus { leaveToolbar() } }
}
