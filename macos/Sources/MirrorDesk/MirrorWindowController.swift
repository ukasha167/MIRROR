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

    var phone: PhoneEndpoint
    private let adbPath: String
    let serverPath: String
    let session: any WindowSession
    let surface = MirrorSurfaceView()
    private let statusLabel = NSTextField(labelWithString: "")
    let window: NSWindow

    // Session state (see MirrorWindowController+Session.swift).
    var status: WindowStatus { didSet { showStatus() } }
    var closing = false
    var retryTask: Task<Void, Never>?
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
    var launcherObserver: Any?
    var overviewObserver: Any?
    /// The App Switcher (see MirrorWindowController+Switcher.swift). Nil over adb.
    var switcher: SwitcherView?
    /// The phone cannot list its apps for the switcher. Until the next session.
    var lacksTasks = false

    /// Without a `session` the window mirrors over adb.
    public init(phone: PhoneEndpoint, adbPath: String, serverPath: String, mode: MirrorMode, app: PhoneApp? = nil,
                session: (any WindowSession)? = nil) {
        self.soloApp = app
        self.phone = phone
        self.adbPath = adbPath
        self.serverPath = serverPath
        self.mode = mode
        self.session = session ?? ScrcpyWindowSession(adbPath: adbPath)
        status = .connecting(phone.transport)
        usesHome = app == nil && self.session.hasHome
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 800),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = app?.name ?? (isDesk ? "\(phone.model) desk" : phone.model)
        lastApp = app?.package
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.backgroundColor = .black
        window.collectionBehavior = [.fullScreenPrimary]
        if soloApp != nil || !isDesk { buildPhoneContent() } else { buildDeskContent() }
        connectInput()
        window.addTitlebarAccessoryViewController(NavigationButtons.controller(
            buttons: app != nil ? [.back] : NavigationButtons.Button.forMode(desk: isDesk),
            action: { [weak self] in self?.send($0) }))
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
        let content = NSView()
        pin(surface, in: content)
        window.contentView = content
        addStatusLabel(over: content)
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
    }

    // MARK: - Size and buttons


    func videoSizeChanged(_ size: CGSize) {
        let first = surface.videoSize == .zero
        surface.videoSize = size
        // Desk mode: the window sets the display's size, not the other way round.
        if !isDesk, first || window.contentAspectRatio != size { fit(size) }
    }

    /// Sizes the window to the video's shape, as large as 85% of the screen allows.
    private func fit(_ video: CGSize) {
        guard video.width > 0, video.height > 0 else { return }
        window.contentAspectRatio = video
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let scale = min(screen.width * 0.85 / video.width, screen.height * 0.85 / video.height)
        let size = CGSize(width: (video.width * scale).rounded(), height: (video.height * scale).rounded())
        let old = window.frame
        window.setContentSize(size)
        // Keep the window's centre where it was when the phone rotates.
        let new = window.frame
        window.setFrameOrigin(NSPoint(x: old.midX - new.width / 2, y: old.midY - new.height / 2))
    }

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
        switcher?.model.close()
        session.stop()
        surface.frames.close()
        onClose?()
    }

    public func windowDidResize(_ notification: Notification) {
        if isDesk { deskWindowResized() }
    }
}
