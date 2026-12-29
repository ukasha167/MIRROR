import AppKit
import Combine
import MirrorLink
import os

/// The app in the Dock. It owns the one window, says when a session starts, and stays when the window closes:
/// clipboard and Quick Share go on until Mirror quits.
@MainActor
public final class DockController: NSObject, NSApplicationDelegate {
    let desk: DeskController
    let connector: PhoneConnector
    private(set) var window: MirrorWindowController?
    /// The window's session finds the link here, since the window opens first.
    private let link = OSAllocatedUnfairLock<PhoneLink?>(initialState: nil)
    private var tools = (adb: "", server: "")
    var lastApp: String?, waitingNotice: (key: String, since: Date)?
    private var usb: UsbPhones?
    private var transfers: AnyCancellable?, networks: AnyCancellable?
    private var watchers: [any NSObjectProtocol] = [], workspaceWatchers: [any NSObjectProtocol] = [], appWatchers: [any NSObjectProtocol] = []
    var continuityWatchers: [AnyCancellable] = []
    private var isScreenLocked = false, isMacAsleep = false
    let idle: IdleWatch
    private let authenticate: @Sendable (String) async -> AuthOutcome
    var settings: NSWindow?
    private(set) lazy var model = DockModel(self)
    private var statusItem: StatusItem?
    var callBanner: CallBannerPanel?, liveUpdateBar: LiveUpdateBar?, songItem: SongItem?
    let spotlight = SpotlightIndexer()
    var widgetStore = WidgetSnapshotStore.standard
    var clipboardChoice: AnyCancellable?

    var keepsToolbar = UserDefaults.standard.bool(forKey: toolbarKey) {
        didSet {
            UserDefaults.standard.set(keepsToolbar, forKey: Self.toolbarKey)
            window?.keepToolbar(keepsToolbar)
            model.update()
        }
    }

    public override convenience init() {
        MirrorWindowController.homeStore = { .standard }
        self.init(
            desk: DeskController(),
            connector: PhoneConnector(authPolicy: { SessionAuthPolicy.load() }, isOnHotspot: { await AndroidHotspot.isJoined() }, resetUsb: UsbReset.run),
            authenticate: LocalAuthenticator.unlock)
        keepClipboardChoice()
    }

    /// Tests give parts that touch no phone.
    init(desk: DeskController, connector: PhoneConnector,
         authenticate: @escaping @Sendable (String) async -> AuthOutcome = { _ in .unlocked },
         idleTimeout: Duration = IdleWatch.timeout) {
        (self.desk, self.connector, self.authenticate) = (desk, connector, authenticate)
        idle = IdleWatch(clock: connector.clock, limit: idleTimeout)
        super.init()
        idle.onIdle = { [weak self] in self?.pause(.idle) }
        desk.onTools = { [weak self] adb, server in self?.found(adb: adb, server: server) }
        desk.onProblem = { [weak self] in self?.connector.report(problem: $0) }
        desk.onLink = { [weak self] service, adb in
            self?.link.withLock { $0 = service.link }
            self?.connector.start(service, adb: adb)
        }
        desk.onLinkState = { [weak self] state, phone in
            self?.connector.linkChanged(to: state, phone)
            self?.window?.restartIfLost()
        }
        desk.share.phoneName = { [weak connector] in connector?.facts.phone }
        connector.onPaired = { [weak self] in self?.window?.restartIfLost() }
        connector.onScreen = { [weak self] in self?.window?.show($0) }
        connector.onFacts = { [weak self] in self?.model.update() }
        connector.onPhone = { [weak self] in self?.phoneChanged($0) }
    }

    // MARK: - NSApplicationDelegate

    public func applicationWillFinishLaunching(_ notification: Notification) {
        // The View menu has its own command for it, and AppKit would add a second one.
        UserDefaults.standard.register(defaults: ["NSFullScreenMenuItemEverywhere": false])
        NSApp.mainMenu = MainMenu.make(for: self)
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        showWindow()
        let usb = UsbPhones { [weak self] seen in Task { @MainActor in self?.connector.usbChanged(seen) } }
        usb.start()
        self.usb = usb
        let dock = DockProgress()
        transfers = desk.transfers.$whole.sink { whole in MainActor.assumeIsolated { dock.show(whole) } }
        networks = desk.$wifiSetup.dropFirst().sink { [weak self] text in
            if let text, text.hasPrefix("Wi-Fi: ") { Task { @MainActor in self?.explain(words("Wi-Fi on this network"), String(text.dropFirst(7))) } }
        }
        statusItem = StatusItem(self)
        watchLockAndSleep()
        startContinuity()
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    public func applicationWillTerminate(_ notification: Notification) {
        savePlace()
        stopContinuity()
        idle.stop()
        usb?.stop()
        connector.stop()
    }

    // MARK: - The window

    func showWindow(from origin: MirrorWindowController.Origin = .dock) {
        if let window {
            if window.window.isMiniaturized { window.window.deminiaturize(nil) }
            window.window.makeKeyAndOrderFront(nil)
            NSApp?.activate()
            if connector.facts.needsUnlock, !connector.facts.isUnlocking { unlock() }
            return
        }
        makeWindow().showMain(at: savedPlace, from: origin)
        connector.isWatched = true
        connector.prepareUnlock()
        if connector.facts.needsUnlock { unlock() } else { window?.restartIfLost() }
    }

    /// Makes the window and shows nothing yet.
    @discardableResult func makeWindow() -> MirrorWindowController {
        let link = self.link
        let session = LinkWindowSession(findLink: { link.withLock { $0 } })
        let phone = connector.saved
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: phone?.title ?? "Mirror"), adbPath: tools.adb, serverPath: tools.server,
            mode: .defaultDesk, phoneShape: true, phoneSize: phone?.screen, isMain: true, session: session)
        self.window = window
        desk.adopt(window, as: .main)
        let adopted = window.onClose
        window.onClose = { [weak self] in
            adopted?()
            self?.windowClosed()
        }
        window.onLost = { [weak self] in self?.lost() }
        window.mayStart = { [weak self] in self?.connector.wantsSession ?? false }
        window.onSession = { [weak self] state in
            self?.connector.sessionChanged(state)
            self?.idle.setActive(state == .live)
            if state == .live { self?.openWaitingNotice(); self?.updateQuickMusic() }
        }
        window.window.onUserActivity = { [weak self] in self?.noteInput() }
        window.onUserActivity = { [weak self] in self?.noteInput() }
        window.isOnCable = { [weak self] in self?.connector.facts.cable == .ready }
        window.onPhoneStatus = { [weak self] in self?.model.update() }
        window.onAppsChanged = { [weak self, weak window] in
            if let catalog = window?.homeCatalog { self?.indexAppsForSpotlight(catalog) }
        }
        window.wallpaperNumber = { [weak self] in self?.connector.saved?.wallpaperNumber ?? 0 }
        window.onWallpaper = { [weak self] in self?.connector.wallpaperCame($0) }
        window.connect?.onAction = { [weak self] in self?.act($0) }
        window.lastApp = lastApp
        window.scale.phoneDpi = phone?.dpi.map { CGFloat($0) }
        window.learned(PhoneBars(hole: phone?.look.hole))
        window.setWallpaper(phone?.look.picture())
        window.keepToolbar(keepsToolbar)
        window.show(connector.screen)
        return window
    }

    private var savedPlace: WindowPlace? {
        let least = window?.window.contentMinSize ?? .zero
        return WindowPlace.load()?.usable(on: NSScreen.screens.map(\.visibleFrame), least: least)
    }

    private func savePlace() {
        window?.shutDrawer()
        window?.place?.save()
    }

    private func windowClosed() {
        savePlace()
        idle.setActive(false)
        lastApp = window?.lastApp
        window = nil
        connector.isWatched = false
        connector.clearUnlock()
        connector.sessionChanged(.none)
    }

    private func found(adb: String, server: String) {
        tools = (adb, server)
        window?.adbPath = adb
        window?.serverPath = server
    }

    private func phoneChanged(_ phone: SavedPhone?) {
        window?.setWallpaper(phone?.look.picture())
        window?.phoneLearned(name: phone?.title ?? "Mirror", size: phone?.screen, dpi: phone?.dpi,
                             hole: phone?.look.hole, resizes: WindowPlace.load() == nil)
    }

    /// A session ended or did not start.
    private func lost() {
        window?.restartIfLost()
        desk.searchIfAway()
        Task { await desk.refresh() }
    }

    // MARK: - Lock, sleep and authentication

    /// A locked or sleeping Mac shows nothing, so the phone should not work for it.
    private func watchLockAndSleep() {
        let distributed = DistributedNotificationCenter.default()
        for (name, locks) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            watchers.append(distributed.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenLockChanged(locks) }
            })
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for (name, sleeps) in [(NSWorkspace.willSleepNotification, true), (NSWorkspace.didWakeNotification, false)] {
            workspaceWatchers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sleepChanged(sleeps) }
            })
        }
        appWatchers.append(NotificationCenter.default.addObserver(forName: SessionAuthPolicy.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.authPolicyChanged() }
        })
    }

    func screenLockChanged(_ isLocked: Bool) {
        isScreenLocked = isLocked
        if isLocked {
            pause(.locked)
        } else if !isMacAsleep, connector.facts.pause == .locked || connector.facts.pause == .asleep {
            resumeFromPause()
        }
    }

    func sleepChanged(_ isAsleep: Bool) {
        isMacAsleep = isAsleep
        if isAsleep {
            if !isScreenLocked { pause(.asleep) }
        } else if !isScreenLocked, connector.facts.pause == .asleep {
            resumeFromPause()
        }
    }

    func pause(_ reason: ConnectFacts.Pause) {
        idle.setActive(false)
        connector.pause(reason)
        window?.endSession()
    }

    func pause(_ isPaused: Bool) {
        if isPaused { pause(.locked) } else { resumeFromPause() }
    }

    func resumeFromPause() {
        connector.pause(nil)
        if connector.facts.needsUnlock {
            if connector.isWatched { unlock() }
        } else {
            tryAgain()
        }
    }

    func unlock() {
        guard connector.beginUnlock() else { return }
        let reason = words("view your phone in Mirror")
        Task { [weak self, authenticate] in
            let outcome = await authenticate(reason)
            self?.finishUnlock(outcome)
        }
    }

    private func finishUnlock(_ outcome: AuthOutcome) {
        connector.finishUnlock(outcome)
        if outcome == .unlocked { tryAgain() }
    }

    private func authPolicyChanged() {
        guard connector.facts.session != .live else { return }
        connector.prepareUnlock()
        if !connector.facts.needsUnlock { window?.restartIfLost() }
    }

    // MARK: - Commands

    var hasPicture: Bool { window != nil && connector.facts.session == .live }
    var hasPhone: Bool { connector.facts.phone != nil }
    var canPair: Bool {
        if case .step = connector.facts.setUp { return false }
        return connector.facts.cable == .ready
    }

    func perform(_ shortcut: WindowShortcut) { window?.perform(shortcut) }

    func tryAgain() {
        connector.tryAgain()
        window?.restartIfLost()
    }

    func pair() { connector.pair() }

    private func act(_ action: ConnectScreen.Action) {
        switch action {
        case .tryAgain: tryAgain()
        case .pair: pair()
        case .showCode: connector.showCode()
        case .endCode: connector.endCode()
        case .resume: resumeFromPause()
        case .unlock: unlock()
        case .copyDetails: copyDetails()
        case .help(let help): explain(help)
        case .allowLocalNetwork:
            if let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") { NSWorkspace.shared.open(page) }
        }
    }

    /// The same as a drop on the window, for somebody who does not drag.
    func chooseFiles() {
        guard let window else { return }
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.allowsMultipleSelection) = (true, true, true)
        panel.message = words("The files go to the Download folder of the phone.")
        panel.prompt = words("Send")
        panel.beginSheetModal(for: window.window) { [weak window, weak panel] answer in
            if answer == .OK, let files = panel?.urls, !files.isEmpty { window?.onDropFiles?(files) }
        }
    }

    func showReceivedFiles() {
        if let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first { NSWorkspace.shared.open(folder) }
    }

    func forget() {
        lastApp = nil
        window?.lastApp = nil
        window?.homeCatalog?.forget()
        window?.shelf.clear()
        WindowPlace.forget()
        forgetContinuity()
        Task {
            do { try await connector.forget { window?.endSession() } } catch {
                explain(words("Mirror forgot the phone, but its program is still on it"),
                        words("Connect the cable, pair the phone and forget it again to remove it. \(Advice(error).what)"))
            }
        }
    }
}
