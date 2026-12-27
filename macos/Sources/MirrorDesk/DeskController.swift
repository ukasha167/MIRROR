import Foundation
import AppKit
import Combine
import MirrorLink

/// Drives the menu bar: finds the phone, keeps clipboard sync running, opens mirror windows.
@MainActor
public final class DeskController: ObservableObject {
    @Published public private(set) var phone: PhoneEndpoint?
    @Published public private(set) var status = "Looking for phone..."
    @Published public private(set) var openWindows: Set<WindowKind> = []
    @Published public private(set) var clipboardActive = false
    @Published public private(set) var quickShare: QuickShareReceiver.State = .off
    /// Latest file push event, for the menu bar. `.idle` once the last message has been shown.
    @Published public private(set) var transfer: FileDropQueue.Event = .idle
    /// The phone is out of reach in the middle of a transfer.
    @Published public internal(set) var transferWaits = false
    var waiting: Set<URL> = []
    /// Result of the last "Use Wi-Fi on This Network", for the menu.
    @Published public private(set) var wifiSetup: String?
    @Published public var clipboardEnabled = true {
        didSet { clipboardChanged() }
    }

    public enum WindowKind: Hashable, Sendable {
        case desk, panelOff
        /// The Dock app's one window. `DockController` makes it.
        case main
        /// A virtual display in the phone's shape, with Mirror Home. The phone stays locked.
        case phone
        /// One phone app on its own virtual display.
        case app(String)
    }

    /// Seconds between `adb devices` checks. Each check is one short adb process. A cable that comes
    /// or goes does not wait for it: see `followCable`.
    static let refreshInterval: UInt64 = 5
    /// Checks between reads of the Wi-Fi address while the cable stays in: once a minute.
    static let checksPerAddressRead = 12

    /// Everything that moves now, for the Dock, the menu bar, Finder and the phone.
    public let transfers = TransferCenter()
    /// Drags, copies and files over the link (see DeskController+Share.swift).
    private(set) lazy var share = ShareCenter(transfers: transfers)
    private(set) lazy var linkClipboard = ShareClipboard(share)
    var outlets: [AnyCancellable] = []
    /// The window that got the files.
    weak var dropWindow: MirrorWindowController?

    // The new link (see DeskController+Link.swift). All nil and false while it is turned off.
    var link: LinkService?
    var linkWatcher: Task<Void, Never>?
    var linkModel: String?
    /// The size of the phone's own screen in dp, once the phone has told it.
    var linkScreen: CGSize?
    @Published var linkState: LinkState?
    /// What went wrong, or what is going on. Takes the place of the state in the menu.
    @Published var linkNote: String?
    @Published var isPairing = false

    // For the Dock app. The menu bar app leaves them empty.
    /// The paths of adb and of the phone's server.
    var onTools: (_ adb: String, _ server: String) -> Void = { _, _ in }
    /// The link is made, and not started yet.
    var onLink: (LinkService, any AdbBridge) -> Void = { _, _ in }
    var onLinkState: (LinkState, PairedPhone?) -> Void = { _, _ in }
    /// Something is wrong with this copy of Mirror.
    var onProblem: (String) -> Void = { _ in }

    private var adb: AdbClient?
    private(set) var server: ScrcpyServer?
    private let locator: (AdbClient) -> PhoneLocator
    private var clipboard: ClipboardBridge?
    private var clipboardSerial: String?
    private(set) var windows: [WindowKind: MirrorWindowController] = [:]
    private var refreshTask: Task<Void, Never>?
    private var cableTask: Task<Void, Never>?
    /// The newest look for the phone.
    private var look: Task<Void, Never>?
    private let quickShareReceiver = QuickShareReceiver()
    private let target = TransferTarget()
    let files: FileDropQueue
    private var transferClear: Task<Void, Never>?
    private var quitWatcher: QuitWatcher?
    /// Checks in a row that found the phone on the cable.
    private var cableChecks = 0
    /// False until the first phone is found and old server files are deleted from it.
    private var clearedPhone = false

    /// Push cap over Wi-Fi while a mirror window is open: half of the 6 MB/s that adb over
    /// Wi-Fi measured on the test network, leaving room for the 1 MB/s video.
    public static let wifiPushLimitWithMirror = 3_000_000

    /// The running app: finds the tools, receives Quick Share and checks for the phone.
    public convenience init() {
        self.init(adb: nil, server: nil, locator: { PhoneLocator(adb: $0) })
        quickShareReceiver.start()
        quitWatcher = QuitWatcher { [weak self] in self?.shutdown() }
        refreshTask = Task { [weak self] in
            await self?.setUpTools()
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: Self.refreshInterval * 1_000_000_000)
            }
        }
    }

    /// Starts nothing by itself. Tests pass a fake adb and call `refresh`.
    init(adb: AdbClient?, server: ScrcpyServer?, locator: @escaping (AdbClient) -> PhoneLocator) {
        self.adb = adb
        self.server = server
        self.locator = locator
        let target = self.target
        files = FileDropQueue { url, progress in
            try await target.send(url, progress: progress)
        }
        files.onEvent = { [weak self] in self?.transferChanged($0) }
        files.onAbort = { target.abort() }
        files.onDiscard = { url in
            Task.detached(priority: .utility) { await target.discard(url) }
        }
        files.most = { target.most }
        target.onWaiting = { [weak self] item, waits in Task { @MainActor in self?.waits(waits, item) } }
        target.onMissing = { item, missing in Task { @MainActor in Self.explainMissing(missing, of: item) } }
        files.onRetry = { [weak self] in Task { await self?.refresh() } }
        followTransfers()
        quickShareReceiver.onChange = { [weak self] in self?.quickShare = $0 }
    }

    // MARK: - Setup

    private func setUpTools() async {
        do {
            let adbPath = try ToolLocator.find("adb")
            let client = AdbClient(adbPath: adbPath)
            // Before `adb` is set, so no session of this run has a forward yet.
            await client.removeOwnForwards()
            adb = client
            cableTask = Task { [weak self] in await self?.followCable(AdbServer(adbPath: adbPath)) }
            server = ScrcpyServer.locate()
            if server == nil {
                status = "The phone server is missing. Run make scrcpy-server"
                onProblem("A part of Mirror is missing (scrcpy-server). Install Mirror again.")
            }
            onTools(adbPath, server?.path ?? "")
            // On its own: the keychain may ask the user something first.
            if LinkService.isEnabled() { Task { await setUpLink(adbPath: adbPath) } }
        } catch {
            status = "\(error)"
            onProblem("\(error)")
        }
    }

    /// Looks for the phone. One look at a time: an old one that ended last would bring back a cable
    /// that is gone.
    public func refresh() async {
        let next = Task { [look] in
            await look?.value
            await findPhone()
        }
        look = next
        await next.value
    }

    private func findPhone() async {
        guard let adb else { return }
        do {
            let found = try await locator(adb).locate(readAddress: cableChecks % Self.checksPerAddressRead == 0)
            cableChecks = found.transport == .usb ? cableChecks + 1 : 0
            if !clearedPhone {
                await adb.removeOwnServerFiles(serial: found.serial)
                clearedPhone = true
            }
            let switchedToUsb = phone?.serial != found.serial && found.transport == .usb && phone?.transport == .wifi
            if phone != found { searchIfAway() }
            publish(\.phone, found)
            updateTarget()
            // A push over Wi-Fi moves to the cable, about 5 times faster here, and continues
            // from the last finished segment.
            if switchedToUsb, files.isSending, !target.movesByItself { files.restartCurrent() }
            windows.values.forEach { $0.use(found) }
            if server != nil { publish(\.status, "Ready") }
            if clipboardSerial != nil && clipboardSerial != found.serial {
                // USB was unplugged (or plugged in): move clipboard sync to the new transport.
                stopClipboard()
            }
            startClipboardIfNeeded()
        } catch {
            cableChecks = 0
            publish(\.phone, nil)
            publish(\.status, "\(error)")
            stopClipboard()
        }
    }

    /// Assigning a `@Published` property redraws the menu bar icon even when the value is the
    /// same. Use this for anything `refresh` sets, since it runs every 5 s.
    private func publish<Value: Equatable>(_ property: ReferenceWritableKeyPath<DeskController, Value>, _ value: Value) {
        if self[keyPath: property] != value { self[keyPath: property] = value }
    }

    // MARK: - Wi-Fi

    /// Needs the cable: only adb can grant the companion app its permissions.
    public var canApproveNetwork: Bool { phone?.transport == .usb }

    /// Lets the phone turn Wireless debugging on whenever it joins the Wi-Fi network it is on
    /// now. Only the menu calls this, so a cafe's Wi-Fi is never trusted by plugging in there.
    public func approveNetwork() {
        guard let adb, let phone, phone.transport == .usb else { return }
        wifiSetup = "Setting up Wi-Fi..."
        Task {
            let outcome = await CompanionSetup(adb: adb).run(serial: phone.serial)
            wifiSetup = "Wi-Fi: \(outcome)"
        }
    }

    // MARK: - Clipboard

    /// Over adb, and only text. The link does it better where it reaches.
    func startClipboardIfNeeded() {
        guard clipboardEnabled, !share.isReady, clipboard == nil, let adb, let server, let phone else { return }
        let session = ScrcpyControlSession(adb: adb, serial: phone.serial, server: server)
        let bridge = ClipboardBridge(session: session)
        bridge.onStatus = { [weak self] message in
            // The session died (phone gone, server killed). The next refresh starts a new one.
            self?.clipboard = nil
            self?.clipboardSerial = nil
            self?.clipboardActive = false
            self?.status = message
        }
        clipboard = bridge
        clipboardSerial = phone.serial
        Task {
            do {
                try await bridge.start()
                clipboardActive = true
            } catch {
                clipboard = nil
                clipboardSerial = nil
                status = "Clipboard sync failed: \(error)"
            }
        }
    }

    func stopClipboard() {
        clipboard?.stop()
        clipboard = nil
        clipboardSerial = nil
        publish(\.clipboardActive, false)
    }

    // MARK: - File transfers

    /// Files and folders dropped on any mirror window. They go to the phone's Download folder in order.
    public func send(_ urls: [URL]) {
        updateTarget()
        files.enqueue(urls)
    }

    public func stopSending() { files.cancelAll() }

    private func transferChanged(_ event: FileDropQueue.Event) {
        transferClear?.cancel()
        note(event)
        if event == .idle {
            // Leave "sent" or "not sent" in the menu for a while, then clear it.
            transferClear = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if !Task.isCancelled { self?.transfer = .idle }
            }
        } else {
            transfer = event
        }
    }

    func updateTarget() {
        let usesLink = linkReaches || (phone == nil && linkIsAway)
        let isWifi = phone?.transport != .usb
        target.set(.init(serial: phone?.serial ?? "", limit: isWifi && !windows.isEmpty ? Self.wifiPushLimitWithMirror : nil,
                         link: usesLink ? link?.link : nil))
    }

    // MARK: - Mirror windows

    public func toggle(_ kind: WindowKind) {
        if let window = windows[kind] {
            window.close()
            return
        }
        open(kind, app: nil)
    }

    /// Opens `app` in its own window, or brings its window to the front.
    public func openAppWindow(_ app: PhoneApp) {
        if let window = windows[.app(app.package)] {
            window.window.makeKeyAndOrderFront(nil)
            return
        }
        open(.app(app.package), app: app)
    }

    private func open(_ kind: WindowKind, app: PhoneApp?) {
        let session = linkSession(for: kind)
        if session == nil { searchIfAway() }
        // The link can reach a phone that adb does not see.
        let away = session.map { _ in PhoneEndpoint(serial: "", transport: .wifi, model: linkModel ?? "Phone") }
        guard let phone = phone ?? away, let server, let adb else { return }
        let mode: MirrorMode = kind == .panelOff ? .panelOff : .defaultDesk
        let window = MirrorWindowController(phone: phone, adbPath: adb.adbPath, serverPath: server.path, mode: mode, app: app,
                                            phoneShape: kind == .phone, phoneSize: linkScreen, session: session)
        adopt(window, as: kind)
        window.show()
    }

    /// Hands the phone's address, files and lost connections on between `window` and this controller.
    func adopt(_ window: MirrorWindowController, as kind: WindowKind) {
        window.onOpenAppWindow = { [weak self] in self?.openAppWindow($0) }
        window.onClose = { [weak self] in
            self?.windows[kind] = nil
            self?.openWindows.remove(kind)
            self?.updateTarget()
        }
        window.onStatus = { [weak self] in self?.status = $0 }
        window.connectShare(share)
        window.surface.onPaste = { [weak self, weak window] in window.map { self?.paste(into: $0) ?? false } ?? false }
        window.onDropFiles = { [weak self, weak window] in
            self?.dropWindow = window
            self?.send($0)
        }
        // The stream broke (cable pulled, Wi-Fi dropped): look for the phone now rather than
        // at the next 5 s check. `refresh` hands the endpoint to the window.
        window.onLost = { [weak self] in self?.windowLost() }
        windows[kind] = window
        openWindows.insert(kind)
        updateTarget()
    }

    public func shutdown() {
        refreshTask?.cancel()
        cableTask?.cancel()
        windows.values.forEach { $0.close() }
        // What the phone holds stays there, and dropping the item again goes on from it.
        files.onDiscard = nil
        files.cancelAll()
        stopClipboard()
        linkWatcher?.cancel()
        link?.stopNow()
        adb?.removeOwnForwardsNow()
    }
}
