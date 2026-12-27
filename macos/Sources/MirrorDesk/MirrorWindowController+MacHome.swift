import AppKit
import MirrorLink
import MirrorRenderer

/// The Mac's own Home in the Dock app's window, and the way of an app from its icon into the window and back. The
/// phone runs the apps, and its own Mirror Home lies under them where nobody sees it. `+Bar` holds the hand on the bar
/// and the App Switcher.
extension MirrorWindowController {
    enum HomeScene { case home, opening, app }

    /// An app that was asked for and is not in the picture yet.
    struct Launch {
        /// Nil: an app from the App Switcher.
        let app: HomeAppId?
        /// The task in front before.
        let before: UInt32
        let limit: DispatchWorkItem
        var isInFront = false
        var hasPicture = false
    }

    private static let launchLimit = 8.0
    /// The app is in front, and its picture still looks like what was there before: it may look much like Home.
    private static let pictureLimit = 0.35
    /// Then it shows whatever comes. Earlier the phone's own Home could show, on a slow connection.
    private static let lastPictureLimit = 2.0
    /// Until then the phone may still tell about an app that is on its way out.
    private static let leaveLimit = 1.5

    var isMacHomeActive: Bool { isMain && session.hasApps && !lacksApps && macHome != nil }
    var isOnMacHome: Bool { isMacHomeActive && homeScene == .home }

    // MARK: - Set-up

    func prepareMacHome() {
        guard let macHome, let stage, let homeCatalog else { return }
        macHome.isHidden = true
        pin(macHome, .below, surface)
        pin(stage, .above, switcher ?? surface)
        let session = self.session
        homeCatalog.ask = { session.ask($0) }
        homeCatalog.onChange = { [weak self, weak macHome] change in
            macHome?.changed(change)
            if case .apps = change { self?.onAppsChanged() }
            if case .icon = change { self?.onAppsChanged() }
        }
        homeCatalog.onUnsupported = { [weak self] in self?.macHomeIsMissing() }
        macHome.onLaunch = { [weak self] in self?.launch($0, from: $1) }
        macHome.onLook = { [weak self] in self?.showState() }
        let frames = surface.frames
        stage.feed = { frames.copy(to: $0) }
        stage.onOpened = { [weak self] in self?.appIsThere() }
        stage.onClosed = { [weak self] in self?.macHome?.takeBack() }
        connectDeck()
    }

    private func pin(_ view: NSView, _ place: NSWindow.OrderingMode, _ other: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        chrome.picture.addSubview(view, positioned: place, relativeTo: other)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: surface.leadingAnchor), view.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            view.topAnchor.constraint(equalTo: surface.topAnchor), view.bottomAnchor.constraint(equalTo: surface.bottomAnchor),
        ])
    }

    func placeMacHome() {
        macHome?.zoom = scale.zoom
        macHome?.phoneCorner = chrome.phoneCorner
        if let overlay { macHome?.bars = overlay.bars }
        stage?.phoneCorner = chrome.phoneCorner
        stage?.zoom = scale.zoom
        switcher?.phoneCorner = chrome.phoneCorner
        switcher?.zoom = scale.zoom
    }

    /// Before each session: the phone tells everything again.
    func startMacHome(reopens app: String?) {
        guard isMain else { return }
        lacksApps = false
        endLaunch()
        stage?.clear()
        macHome?.takeBack()
        homeCatalog?.sessionReset()
        homeScene = app == nil ? .home : .app
        (hadApp, lastFront) = (false, nil)
        macHome?.setCover(app == nil ? 0 : 1)
        showScene()
        guard app != nil else { return }
        // The app may be gone from the phone.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, homeScene == .app, !hadApp, screen.isHome else { return }
            arriveHome()
        }
    }

    /// The helper is too old, or this Android version lacks something. The phone's own Mirror Home shows instead.
    func macHomeIsMissing() {
        guard isMacHomeActive else { return }
        endLaunch()
        stage?.clear()
        lacksApps = true
        macHome?.isHidden = true
        if connect?.covers != true { surface.isHidden = false }
        showState()
    }

    // MARK: - What is in the window

    /// Shows what belongs to the scene, unless the connect screen covers it.
    func showScene() {
        guard isMacHomeActive, connect?.covers != true else { return }
        surface.isHidden = homeScene != .app
        // Nothing of Home shows behind an app, so macOS need not draw it.
        macHome?.isHidden = homeScene == .app
        showState()
    }

    private func arriveHome() {
        homeScene = .home
        lastApp = nil
        macHome?.setCover(0, after: 0.3)
        showScene()
        focusScene()
    }

    /// The keyboard goes to what the user sees.
    func focusPicture() { if isMacHomeActive { focusScene() } else { window.makeFirstResponder(surface) } }

    private func focusScene() {
        guard connect?.screen == nil, switcher?.isShown != true else { return }
        switch homeScene {
        case .home: window.makeFirstResponder(macHome)
        case .opening: window.makeFirstResponder(nil)
        case .app: window.makeFirstResponder(surface)
        }
    }

    // MARK: - Into the window

    func look(_ app: HomeAppId?, package: String, name: String = "", icon: CGImage? = nil) -> AppLook {
        let info = app.flatMap { homeCatalog?.info(for: $0) } ?? homeCatalog?.info(forPackage: package)
        return AppLook(package: package, name: info?.label ?? name, icon: info.flatMap { homeCatalog?.icon(for: $0.id) } ?? icon,
                       iconCorner: homeCatalog?.iconCorner ?? 0.5, start: info.flatMap { HomeIconArt.colour($0.startColor) },
                       last: shelf[package])
    }

    func launch(_ app: HomeAppId, from place: IconPlace) {
        guard isMacHomeActive, status == .live || status == .weak, let macHome, let stage, let homeCatalog else { return }
        forgetAway()
        switcher?.cancel()
        macHome.sendAway(app, package: app.packageName)
        stage.open(look(app, package: app.packageName), from: place)
        macHome.setCover(1, after: 0.3)
        (openedApp, lastApp) = (app, app.packageName)
        waitForApp(app)
        homeCatalog.launch(app) { [weak self] result in
            guard let self, pending?.app == app else { return }
            guard result.outcome == .done else { return launchFailed() }
            // It may have been in front all the time, and then the phone has no news.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, pending?.app == app, let front = screen.front, front.task != 0 else { return }
                reveal()
            }
        }
    }

    /// Until the phone shows the app, the card shows its last picture, or the colour and icon that Android shows too.
    func waitForApp(_ app: HomeAppId?) {
        endLaunch()
        homeScene = .opening
        showScene()
        focusScene()
        let limit = DispatchWorkItem { [weak self] in self?.launchFailed() }
        pending = Launch(app: app, before: screen.front?.task ?? 0, limit: limit)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.launchLimit, execute: limit)
        watch?.awaitApp(after: surface.frames.shown, isSameApp: lastApp != nil && lastApp == lastFront) { [weak self] in
            Task { @MainActor in
                self?.pending?.hasPicture = true
                self?.revealIfReady()
            }
        }
    }

    func endLaunch() {
        pending?.limit.cancel()
        pending = nil
        watch?.stopAwaitingApp()
    }

    private func revealIfReady() {
        if let pending, pending.isInFront, pending.hasPicture { reveal() }
    }

    private func reveal() {
        endLaunch()
        guard let stage else { return }
        guard turn.waits else { return stage.showLive() }
        stage.whenWhole { [weak self] in self?.turn(openingCard: $0) }
    }

    func appIsThere() {
        homeScene = .app
        hadApp = true
        showScene()
        macHome?.takeBack()
        macHome?.resetOverlays()
        focusScene()
        turnAfterOpening()
    }

    private func launchFailed() {
        guard pending != nil else { return }
        let name = pending?.app.flatMap { homeCatalog?.info(for: $0)?.label } ?? words("The app")
        goHome()
        macHome?.say(words("\(name) did not open. Try again, or open it on the phone."))
    }

    // MARK: - Back Home

    /// The window's app as a card with its newest picture.
    func cardOfApp() -> AppCard? {
        guard let stage else { return nil }
        let package = screen.front?.app ?? lastApp ?? ""
        let card = AppCard(look(appId(of: package), package: package, name: screen.front?.label ?? ""), full: surface.bounds.size,
                           zoom: scale.zoom, at: stage.whole)
        // A hidden screen is black here. Its card keeps the icon.
        if !screen.isHidden, let picture = surface.frames.shown, let data = CVPixelBufferGetIOSurface(picture)?.takeUnretainedValue() {
            card.show(picture: data, owner: picture)
            shelf.keep(picture, of: package)
        }
        return card
    }

    private func appId(of package: String) -> HomeAppId? { openedApp?.packageName == package ? openedApp : nil }

    /// The app shrinks into its icon, from the window, from under the hand, or on its way in. `card`: from the App
    /// Switcher.
    func goHome(card: AppCard? = nil, hand: CGVector = .zero, asksPhone: Bool = true) {
        guard let macHome, let stage else { return }
        if isWindowTurned, !chrome.isFullScreen {
            turnHome(card)
            homeScene = .home
            (lastApp, leftAt) = (nil, ProcessInfo.processInfo.systemUptime)
            showScene()
            focusScene()
            if asksPhone { showHome() }
            return
        }
        let card = card ?? (stage.state == .empty || stage.state == .closing ? (homeScene == .app ? cardOfApp() : nil) : nil)
        let package = card?.look.package ?? stage.card?.look.package ?? ""
        let app = appId(of: package)
        endLaunch()
        let place = macHome.iconPlace(of: app, package: package)
        if place != nil { macHome.sendAway(app, package: package) }
        homeScene = .home
        (lastApp, leftAt) = (nil, ProcessInfo.processInfo.systemUptime)
        macHome.resetOverlays()
        macHome.setCover(0, after: 0.3)
        showScene()
        stage.close(card, into: place, hand: hand)
        focusScene()
        if asksPhone { showHome() }
    }

    /// The Home button, Cmd-1 and a click on the bar.
    func macHomePressed() {
        guard let macHome else { return }
        closeQuickSettings()
        forgetAway()
        if switcher?.isShown == true { return leaveDeck() }
        switcher?.cancel()
        guard homeScene == .home else { return goHome() }
        if macHome.hasOverlay { macHome.closeOverlays() } else { macHome.turn(to: 0) }
        macHome.setCover(0, after: 0.3)
        showHome()
    }

    /// Cmd-3.
    func openSearch() {
        guard isMacHomeActive, connect?.screen == nil else { return }
        closeQuickSettings()
        if homeScene != .home || switcher?.isShown == true { macHomePressed() }
        macHome?.openList(typing: "")
    }

    // MARK: - News from the phone

    func macHomeFrontChanged(_ front: FrontApp) {
        guard isMacHomeActive else { return }
        guard front.task != 0 else {
            // It closed itself. An app that moved to the phone leaves a message in its place.
            guard homeScene == .app, hadApp, screen.away == nil else { return }
            if switcher?.isShown == true { homeScene = .home } else { goHome(asksPhone: false) }
            return
        }
        (hadApp, lastFront) = (true, front.app)
        switch homeScene {
        case .opening:
            guard let pending, front.task != pending.before else { return }
            self.pending?.isInFront = true
            revealIfReady()
            // A timer of an earlier launch must not end the wait of this one.
            let launch = pending.limit
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.pictureLimit) { [weak self] in
                guard let self, self.pending?.limit === launch else { return }
                watch?.awaitAnyChange(newest: surface.frames.shown)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.lastPictureLimit) { [weak self] in
                if let self, self.pending?.limit === launch { reveal() }
            }
        case .home:
            let age = ProcessInfo.processInfo.systemUptime - leftAt
            guard age < Self.leaveLimit else { return showFront() }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.leaveLimit - age + 0.05) { [weak self] in
                guard let self, homeScene == .home, let front = screen.front, front.task != 0 else { return }
                showFront()
            }
        case .app: break
        }
    }

    /// An app came to the front that nobody opened here, as after "Use Here".
    private func showFront() {
        guard switcher?.isShown != true, let front = screen.front else { return }
        stage?.clear()
        macHome?.setCover(1)
        lastApp = front.app
        appIsThere()
    }
}
