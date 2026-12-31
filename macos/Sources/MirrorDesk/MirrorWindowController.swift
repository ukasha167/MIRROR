import AppKit
import MirrorLink
import MirrorRenderer

/// One native mirror window: video, input, Android navigation buttons and file drop.
///
/// The window stays open until the user closes it. When the stream breaks (cable pulled,
/// Wi-Fi drop, phone restart) it shows "Reconnecting" and starts a new session as soon as the
/// controller hands it an endpoint through `use(_:)`, over USB or Wi-Fi. A session that follows
/// the phone by itself is started again only after it ended, by `restartIfLost()`.
@MainActor
public final class MirrorWindowController: NSObject, NSWindowDelegate {
    public let mode: MirrorMode
    public var onClose: (() -> Void)?
    public var onStatus: ((String) -> Void)?
    /// Called on any thread for each frame, as it goes on screen.
    public var onFrame: (@Sendable () -> Void)? { didSet { connectFrames() } }
    public var onDropFiles: (([URL]) -> Void)?
    /// User interacted with the window (click, key, scroll, shortcut, or file drop).
    var onUserActivity: () -> Void = {}
    /// The session ended. The owner looks for the phone and calls `use(_:)` or `restartIfLost()`, but not after `onStoppedOnPhone`.
    public var onLost: (() -> Void)?, onStoppedOnPhone: (() -> Void)?
    /// Desk launcher: the user asked for an app in its own window.
    public var onOpenAppWindow: ((PhoneApp) -> Void)?
    /// Set for a window that shows one app on its own virtual display, with no launcher.
    public let soloApp: PhoneApp?
    /// The window opens in the phone's shape and has no dock of the Mac's: Mirror Home has one.
    let isPhone: Bool
    /// The Dock app's window: glass behind the phone, a connect screen, and the main menu for the keys. It
    /// opens without a phone and starts no session by itself (see MirrorWindowController+Main.swift).
    let isMain: Bool
    let connect: ConnectView?
    let shadow: PhoneShadow?
    /// What the Mac draws over the picture (see MirrorWindowController+Screen.swift).
    let overlay: ScreenOverlay?
    /// The Mac's own Home and the apps on their way (see MirrorWindowController+MacHome.swift and +Bar.swift).
    let homeCatalog: HomeCatalog?
    let macHome: HomeView?
    let stage: AppStageView?
    let shelf = PictureShelf()
    var homeScene = HomeScene.home { didSet { if homeScene == .home, isWindowTurned || turn.waits || turnWork != nil { turnUpright() } } }
    var pending: Launch?
    /// Which copy of an app is open: a work profile has the same package name.
    var openedApp: HomeAppId?
    /// An app was in front in this session.
    var hadApp = false
    /// The last app that was in front.
    var lastFront: String?
    /// When the user last went Home.
    var leftAt = -Double.infinity
    /// Where the hand on the bar has the app.
    var barPlace: CardPlace?
    /// The phone cannot tell its apps. Until the next session.
    var lacksApps = false
    /// Without the Mac's own Home: the App Switcher opened, and the hand is still down.
    var barHasRested = false
    var screen = ScreenState()
    // See MirrorWindowController+Share.swift.
    var share: ShareCenter?, drags: WindowDrags?
    var onPhoneStatus: () -> Void = {}
    var onAppsChanged: () -> Void = {}, isOnCable: () -> Bool = { false }
    var shelfOfRecents: RecentShelf?, drawer: RecentDrawer?
    let chip = SavedChip()
    weak var dropRing: DropRing?
    var back = BackState() // See MirrorWindowController+Back.swift.
    private(set) var watch: PictureWatch?
    private var beat: PictureBeat<CVPixelBuffer>?
    /// Behind an app that is dragged up by the bar at the bottom.
    let wall = NSView()
    var isAppMoved = false
    /// The app shrinks on its way Home (see MirrorWindowController+Home.swift).
    var isLeaving = false
    var homeLimit: DispatchWorkItem?
    /// Mirror Home opens in about 70 ms. After `longest`, or `pictures` after the phone said that Home is in
    /// front, the picture comes back whatever it shows. In seconds. Tests replace it.
    var homeWait = (longest: 1.0, pictures: 0.4)
    /// How the session does, for the connect screen.
    var onSession: (ConnectFacts.Session) -> Void = { _ in }
    /// False: `restartIfLost` waits. The Dock app gives up after a few failures.
    var mayStart: () -> Bool = { true }
    /// Android's number of the wallpaper that the Mac has, or 0, and what to do with a newer one.
    var wallpaperNumber: () -> UInt32 = { 0 }
    var onWallpaper: (PhoneWallpaper) -> Void = { _ in }
    var hasPicture = false
    private(set) var firstPicture: FirstPicture?
    var blurWork: DispatchWorkItem?
    /// "Always Show Toolbar".
    var keepsToolbar = false
    /// The phone's own screen, in dp.
    var phoneSize: CGSize
    /// Turns the picture's size into the virtual display's.
    var scale: DisplayScale

    var phone: PhoneEndpoint
    /// Empty in the Dock app until it has found its tools.
    var adbPath: String
    var serverPath: String
    let session: any WindowSession
    let surface = MirrorSurfaceView()
    private let statusLabel = NSTextField(labelWithString: "")
    let window: PhoneWindow

    // The toolbar and the window's size (see MirrorWindowController+Chrome.swift).
    let chrome: ChromeView
    let buttons: [NavigationButtons.Button]
    /// The window's size when the user began to drag an edge.
    var dragStart: CGSize?
    /// The part of the screen that a window may use. Tests replace it: sizes depend on it.
    var findScreen: (NSWindow) -> CGRect = {
        ($0.screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }
    /// The picture's shape when full screen began. The phone may turn meanwhile.
    var shapeBeforeFullScreen: CGSize?

    // A window that nobody sees (see MirrorWindowController+Cover.swift). Tests replace the first.
    lazy var isCovered: () -> Bool = { [window] in window.isVisible && !window.occlusionState.contains(.visible) || window.isMiniaturized }
    /// Seconds. Switching between windows or Spaces covers it for a moment, and the end of a pause costs a key frame.
    var coverTime = 2.0
    var coverWork: DispatchWorkItem?
    var isVideoPaused = false

    // The window on its side (see MirrorWindowController+Turn.swift).
    var turn = DisplayTurn()
    var turnPanel: TurnPanel?
    var turnWork: DispatchWorkItem?
    /// The window takes the shape that the display has already.
    var isTurning = false

    // Session state (see MirrorWindowController+Session.swift).
    var status: WindowStatus { didSet { showStatus() } }
    var closing = false
    var retryTask: Task<Void, Never>?
    /// What the session was started with.
    var startMode = MirrorMode.panelOff
    /// The phone made a new, empty display while it was away.
    var displayIsNew = false

    // Panel-off mode (see MirrorWindowController+PowerKey.swift).
    var powerWatcher: PowerKeyWatcher?
    /// True until the user presses the phone's power key. Then the phone's panel stays on,
    /// including after a reconnect.
    var panelOffWanted = true

    // Desk mode state (see MirrorWindowController+Desk.swift).
    /// True while Mirror Home on the phone is this desk's launcher. False: the Mac draws one.
    var usesHome: Bool
    var loadingApps = false
    /// Tests replace it: the real one works on the phone and on this Mac's icon cache.
    var listApps = PhoneApps.load(adb:serial:serverPath:)
    let apps = DeskAppsModel()
    var displayID: Int?
    /// The app last opened on the virtual display, reopened after a reconnect.
    var lastApp: String?
    var resizeWork: DispatchWorkItem?
    /// During a change of the window's size that leaves the apps' layout as it is.
    var keepsLayout = false
    var launcherObserver: Any?
    var overviewObserver: Any?
    /// The App Switcher (see MirrorWindowController+Switcher.swift). Nil over adb.
    var switcher: SwitcherView?
    /// The phone cannot list its apps for the switcher. Until the next session.
    var lacksTasks = false

    /// Only the real app sets the user's own folder. Tests and the gallery of screens must never write there.
    static var homeStore: () -> HomeStore = { .throwaway() }

    /// Without a `session` the window mirrors over adb. `phoneShape` opens a virtual display in the
    /// phone's shape, not the desk's.
    public init(phone: PhoneEndpoint, adbPath: String, serverPath: String, mode: MirrorMode, app: PhoneApp? = nil,
                phoneShape: Bool = false, phoneSize: CGSize? = nil, isMain: Bool = false, session: (any WindowSession)? = nil) {
        homeCatalog = isMain ? HomeCatalog(store: Self.homeStore()) : nil
        macHome = homeCatalog.map { HomeView(catalog: $0) }
        stage = isMain ? AppStageView() : nil
        self.isMain = isMain
        connect = isMain ? ConnectView() : nil
        shadow = isMain ? PhoneShadow() : nil
        overlay = isMain ? ScreenOverlay() : nil
        self.soloApp = app
        isPhone = phoneShape && app == nil && mode != .panelOff
        self.phoneSize = phoneSize ?? DisplayScale.usualPhone
        scale = isPhone ? .phone : .window
        self.phone = phone
        self.adbPath = adbPath
        self.serverPath = serverPath
        self.mode = mode
        self.session = session ?? ScrcpyWindowSession(adbPath: adbPath)
        status = isMain ? .lost : .connecting(phone.transport)
        usesHome = app == nil && self.session.hasHome
        let edges = isMain ? ChromeEdges.sheet : .pill
        window = PhoneWindow(picture: CGSize(width: 400, height: 800), edges: edges)
        buttons = isMain ? [.home, .recents, .quickSettings, .shelf] : app != nil ? [.back] : NavigationButtons.Button.forMode(desk: mode != .panelOff)
        chrome = ChromeView(buttons: buttons, edges: edges)
        super.init()
        window.title = app?.name ?? (isDesk && !isPhone ? words("\(phone.model) desk") : phone.model)
        lastApp = app?.package
        window.delegate = self
        window.contentView = chrome
        window.contentMinSize = chrome.edges.window(for: CGSize(width: ChromeLayout.minWidth, height: 100))
        if soloApp != nil || !isDesk { buildPhoneContent() } else { buildDeskContent() }
        connectInput()
        connectChrome()
        if isMain { prepareMain() }
    }

    var isDesk: Bool { mode != .panelOff }

    public func show() {
        if isDesk { sizeDeskWindow() }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        startSession()
    }
    public func close() { window.close() }

    // MARK: - Layout

    private func buildPhoneContent() {
        pin(surface, in: chrome.picture)
        addStatusLabel(over: chrome.picture)
    }

    func pin(_ view: NSView, in parent: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: parent.leadingAnchor), view.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            view.topAnchor.constraint(equalTo: parent.topAnchor), view.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
        ])
    }

    func addStatusLabel(over parent: NSView) {
        statusLabel.font = .systemFont(ofSize: 15, weight: .medium)
        statusLabel.textColor = .white
        statusLabel.alignment = .center
        statusLabel.isHidden = true
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: surface.centerYAnchor),
            statusLabel.widthAnchor.constraint(lessThanOrEqualTo: surface.widthAnchor, constant: -40),
        ])
    }

    private func connectFrames() {
        let frames = surface.frames
        let first = isMain ? FirstPicture { [weak self] in self?.firstPictureCame() } : nil
        firstPicture = first
        let watch = isMain ? PictureWatch { [weak self] glance in Task { @MainActor in self?.seen(glance) } } : nil
        self.watch = watch
        // All of them see a picture when it goes on screen, so none is ahead of what the user sees.
        let beat = PictureBeat<CVPixelBuffer> { [onFrame] buffer in
            frames.submit(pixelBuffer: buffer)
            watch?.came(buffer)
            first?.came(buffer)
            onFrame?()
        }
        beat.follow(chrome)
        session.onPicture = { beat.came($0) }
        self.beat?.close()
        self.beat = beat
    }

    private func connectInput() {
        let session = self.session
        surface.onControl = { session.sendControl($0) }
        surface.onTrackpad = { session.trackpad($0, old: $1) }
        surface.onText = { session.type($0) }
        surface.scrolling = { .load() }
        surface.onBackButton = { [weak self] in self?.send(.back) }
        surface.density = { [weak self] in
            guard case .desk(_, _, let dpi) = self?.currentMode else { return nil }
            return dpi
        }
        connectFrames()
        session.onEvent = { [weak self] event in Task { @MainActor in self?.received(event) } }
    }

    private func showStatus() {
        if isMain { return showMainStatus() }
        statusLabel.stringValue = status.overlay ?? ""
        statusLabel.isHidden = status.overlay == nil
        // The last picture stays behind this text and may be white.
        statusLabel.backgroundColor = NSColor.black.withAlphaComponent(0.6)
        statusLabel.drawsBackground = status == .reconnecting
        window.subtitle = status.subtitle
        showNotice()
    }

    // MARK: - Buttons

    func send(_ button: NavigationButtons.Button) {
        onUserActivity()
        if button == .quickSettings { return toggleQuickSettings() }
        if button == .shelf { return toggleShelf() }
        if button == .back, quickSettings?.isOpen == true { return closeQuickSettings() }
        if button == .back, isOnMacHome { return switcher?.isShown == true ? switcher!.close(.back) : macHome!.closeOverlays() }
        if isDesk, deskHandles(button) { return }
        switch button {
        // Android drops keys on a hidden screen.
        case .back: if screen.isHidden { session.ask(.goBack) } else { press(.back) }
        case .home: press(.home)
        case .recents: press(.appSwitch)
        case .notifications: session.sendControl(ScrcpyControlEncoder.expandNotificationPanel())
        case .apps, .shelf, .quickSettings: break
        }
    }

    private func press(_ key: ScrcpyControlEncoder.AndroidKeyCode) {
        ScrcpyControlEncoder.tapKeycode(key.rawValue).forEach { session.sendControl($0) }
    }

    func runAdb(_ arguments: [String]) {
        _ = try? Process.run(URL(fileURLWithPath: adbPath), arguments: arguments)
    }

    var adb: String { adbPath }

    // MARK: - NSWindowDelegate

    public func windowWillClose(_ notification: Notification) {
        closing = true
        retryTask?.cancel()
        powerWatcher?.stop()
        powerWatcher = nil
        resizeWork?.cancel()
        shutDrawer()
        chrome.reveal.hideNow()
        turnWork?.cancel()
        coverWork?.cancel()
        endTurnPanel()
        switcher?.model.close()
        session.stop()
        beat?.close()
        surface.frames.close()
        if isMain { mainClosed() }
        onClose?()
    }

    public func windowDidResize(_ notification: Notification) {
        if isMain { placeShadow() }
        guard isDesk, !isTurning else { return }
        if !keepsLayout {
            surface.holdPicture()
            macHome?.veilUp()
        }
        deskWindowResized()
    }
}
