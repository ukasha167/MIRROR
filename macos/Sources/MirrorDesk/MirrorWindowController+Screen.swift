import AppKit
import MirrorLink
import MirrorRenderer

/// The Mac's own parts over the phone's picture, in the Dock app's window. `Screen/` holds the views, and
/// `ScreenState` what is known.
extension MirrorWindowController {
    func prepareScreen() {
        guard let overlay else { return }
        wall.wantsLayer = true
        wall.layer?.contentsGravity = .resizeAspectFill
        wall.isHidden = true
        overlay.isHidden = true
        // Over the App Switcher and an app that moves, too: the bar works all the time.
        pin(overlay, in: chrome.picture, .above)
        chrome.picture.addSubview(overlay, positioned: .above, relativeTo: stage ?? switcher ?? surface)
        pin(wall, in: chrome.picture, .below)
        overlay.onBack = { [weak self] in self?.send(.back) }
        overlay.onOpenOnPhone = { [weak self] in self?.openFrontOnPhone() }
        overlay.onUseHere = { [weak self] in self?.switcher?.model.bringHere($0) }
        overlay.iconCorner = { [weak self] in self?.homeCatalog?.iconCorner ?? 0.5 }
        overlay.blurredPicture = { [weak self] in self?.watch?.blurredPicture }
        overlay.homeBar.onScroll = { [weak self] in
            // On Home it would pull up the app list.
            if self?.screen.isHome == false { self?.surface.scrollWheel(with: $0) }
        }
        overlay.homeBar.onGesture = { [weak self] in self?.homeBar($0) }
        surface.onInput = { [weak self] in self?.inputCame() }
        surface.onBackSwipe = { [weak self] in self?.backSwipe($0) }
        prepareQuickSettings()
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
        placeMacHome()
    }

    // MARK: - News

    /// A new session: the phone tells everything again.
    func forgetScreen() {
        screen = ScreenState()
        quickSettings?.reset()
        forgetBack()
        watch?.reset()
        showState()
    }

    func received(_ news: LinkSession.ScreenNews) {
        if case .front(let front) = news { appChanged(front) }
        switch news {
        case .field(let field): return surface.received(field)
        case .caret(let caret): return surface.received(caret)
        case .hardKeyboard(let keyboard): return surface.received(keyboard)
        case .back(let answer) where back.waits: return backAnswered(answer)
        case .depth(let depth): return back.history.changed(depth.task, screens: Int(depth.screens))
        case .backTarget(let target): return backLeads(target)
        case .quickSettings(let state): return receivedQuickSettings(state)
        case .back(let answer) where answer.outcome != .done: onStatus?("The phone did not go back: \(answer.detail)")
        case .openedOnPhone(let answer) where answer.outcome != .done:
            onStatus?("The app stays here: \(answer.detail)")
            failed(words("The app did not open on the phone. Unlock the phone and try again."))
        default: break
        }
        guard isMain else { return }
        if case .wallpaper(let wallpaper) = news, wallpaper.changed { onWallpaper(wallpaper) }
        // Android makes its colours from the wallpaper.
        if case .style(let new) = news, let old = screen.style, new != old { askForWallpaper() }
        ask(screen.received(news))
        if case .status = news { onPhoneStatus() }
        watch?.home.front(isHome: screen.isHome)
        if case .front(let front) = news { macHomeFrontChanged(front) }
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

    func showState() {
        let wasInUse = overlay?.inUse != nil
        overlay?.phoneName = window.title
        overlay?.home = isOnMacHome ? (macHome?.isLight == true ? .light : .dark) : .none
        overlay?.homeIsLightBelow = macHome?.isLightBelow == true
        overlay?.homeCoversStatus = macHome?.coversStatus == true
        overlay?.show(screen)
        describePicture()
        surface.takesBackSwipes = isMain && screen.takesBackSwipes
        guard wasInUse != (screen.away != nil) else { return }
        // Letters are not for the screen behind the message.
        if !wasInUse, window.firstResponder === surface {
            window.makeFirstResponder(nil)
        } else if wasInUse, window.firstResponder === window {
            focusPicture()
        }
    }

    /// VoiceOver cannot read what an app shows: the picture is a video. It says at least which app it is.
    private func describePicture() {
        let app = screen.front.flatMap { $0.task == 0 || $0.label.isEmpty ? nil : $0.label }
        let label = app.map { words("\($0) on \(window.title)") } ?? words("Screen of \(window.title)")
        guard surface.accessibilityLabel() != label else { return }
        surface.setAccessibilityElement(true)
        surface.setAccessibilityRole(.group)
        surface.setAccessibilityLabel(label)
        surface.setAccessibilityHelp(words("A video of the phone's screen. Its texts can be read with TalkBack on the phone."))
    }

    /// Android hides the app's screen here.
    var canOpenOnPhone: Bool { status == .live && screen.isHidden && screen.away == nil && !isOnMacHome }

    /// The user goes on here without the app that the phone shows.
    func forgetAway() {
        guard screen.away != nil else { return }
        screen.forgetAway()
        showState()
    }

    func learned(_ bars: PhoneBars) {
        guard let overlay, overlay.bars != bars else { return }
        overlay.bars = bars
        placeMacHome()
        if status == .live || status == .weak { askForBars() }
    }

    /// The apps keep space for the bars. The number of pixels follows the display's density.
    func askForBars() {
        guard let overlay, case .desk(_, _, let dpi) = currentMode else { return }
        session.ask(.reserveBars(overlay.bars.request(dpi: dpi)))
    }

    /// The user may have changed it since the last session.
    func askForWallpaper() {
        if isMain { session.ask(.wallpaper(GetWallpaper(known: wallpaperNumber()))) }
    }

    func openFrontOnPhone() {
        guard let task = screen.front?.task, task != 0 else { return }
        session.ask(.openOnPhone(OpenOnPhone(task: task)))
        // What was under it may be nothing.
        lastApp = nil
        showHome()
    }
}
