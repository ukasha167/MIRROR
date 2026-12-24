import AppKit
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
    /// Called on the decoder's thread for each decoded frame.
    public var onFrame: (@Sendable () -> Void)? { didSet { connectFrames() } }
    public var onDropFiles: (([URL]) -> Void)?
    /// The session ended. The owner should look for the phone and call `use(_:)` or
    /// `restartIfLost()`.
    public var onLost: (() -> Void)?
    /// Desk launcher: the user asked for an app in its own window.
    public var onOpenAppWindow: ((PhoneApp) -> Void)?
    /// Set for a window that shows one app on its own virtual display, with no launcher.
    public let soloApp: PhoneApp?
    /// The window opens in the phone's shape and has no dock of the Mac's: Mirror Home has one.
    let isPhone: Bool
    /// The phone's own screen, in dp.
    let phoneSize: CGSize
    /// Turns the picture's size into the virtual display's.
    var scale: DisplayScale

    var phone: PhoneEndpoint
    private let adbPath: String
    let serverPath: String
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

    /// Without a `session` the window mirrors over adb. `phoneShape` opens a virtual display in the
    /// phone's shape, not the desk's.
    public init(phone: PhoneEndpoint, adbPath: String, serverPath: String, mode: MirrorMode, app: PhoneApp? = nil,
                phoneShape: Bool = false, phoneSize: CGSize? = nil, session: (any WindowSession)? = nil) {
        self.soloApp = app
        isPhone = phoneShape && app == nil && mode != .panelOff
        self.phoneSize = phoneSize ?? DisplayScale.usualPhone
        scale = isPhone ? .phone : .window
        self.phone = phone
        self.adbPath = adbPath
        self.serverPath = serverPath
        self.mode = mode
        self.session = session ?? ScrcpyWindowSession(adbPath: adbPath)
        status = .connecting(phone.transport)
        usesHome = app == nil && self.session.hasHome
        window = PhoneWindow(picture: CGSize(width: 400, height: 800))
        buttons = app != nil ? [.back] : NavigationButtons.Button.forMode(desk: mode != .panelOff)
        chrome = ChromeView(buttons: buttons)
        super.init()
        window.title = app?.name ?? (isDesk && !isPhone ? "\(phone.model) desk" : phone.model)
        lastApp = app?.package
        window.delegate = self
        window.contentView = chrome
        window.contentMinSize = ChromeLayout.window(for: CGSize(width: ChromeLayout.minWidth, height: 100))
        if soloApp != nil || !isDesk { buildPhoneContent() } else { buildDeskContent() }
        connectInput()
        connectChrome()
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
            view.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            view.topAnchor.constraint(equalTo: parent.topAnchor),
            view.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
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
        session.onPicture = { [onFrame] buffer in
            frames.submit(pixelBuffer: buffer)
            onFrame?()
        }
    }

    private func connectInput() {
        let session = self.session
        surface.onControl = { session.sendControl($0) }
        surface.onDropFiles = { [weak self] urls in self?.onDropFiles?(urls) }
        connectFrames()
        session.onEvent = { [weak self] event in
            Task { @MainActor in self?.received(event) }
        }
    }

    private func showStatus() {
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
        if isDesk, deskHandles(button) { return }
        switch button {
        case .back: press(.back)
        case .home: press(.home)
        case .recents: press(.appSwitch)
        case .notifications: session.sendControl(ScrcpyControlEncoder.expandNotificationPanel())
        case .apps: break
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
        chrome.reveal.hideNow()
        switcher?.model.close()
        session.stop()
        surface.frames.close()
        onClose?()
    }

    public func windowDidResize(_ notification: Notification) {
        guard isDesk else { return }
        if !keepsLayout { surface.holdPicture() }
        deskWindowResized()
    }
}
