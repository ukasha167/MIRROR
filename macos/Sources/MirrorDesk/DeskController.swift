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
    /// Result of the last "Use Wi-Fi on This Network", for the menu.
    @Published public private(set) var wifiSetup: String?
    @Published public var clipboardEnabled = true {
        didSet { clipboardEnabled ? startClipboardIfNeeded() : stopClipboard() }
    }

    public enum WindowKind: Hashable, Sendable {
        case desk, panelOff
        /// One phone app on its own virtual display.
        case app(String)
    }

    /// Seconds between `adb devices` checks. Each check is one short adb process.
    static let refreshInterval: UInt64 = 5
    /// Checks between reads of the Wi-Fi address while the cable stays in: once a minute.
    static let checksPerAddressRead = 12

    // The new link (see DeskController+Link.swift). All nil and false while it is turned off.
    var link: LinkService?
    var linkWatcher: Task<Void, Never>?
    var linkModel: String?
    @Published var linkState: LinkState?
    /// What went wrong, or what is going on. Takes the place of the state in the menu.
    @Published var linkNote: String?
    @Published var isPairing = false

    private var adb: AdbClient?
    private(set) var server: ScrcpyServer?
    private let locator: (AdbClient) -> PhoneLocator
    private var clipboard: ClipboardBridge?
    private var clipboardSerial: String?
    private(set) var windows: [WindowKind: MirrorWindowController] = [:]
    private var refreshTask: Task<Void, Never>?
    private let quickShareReceiver = QuickShareReceiver()
    private let target = TransferTarget()
    private let files: FileDropQueue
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
            try target.pusher().push(url, progress: progress)
        }
        files.onEvent = { [weak self] in self?.transferChanged($0) }
        files.onAbort = { target.abort() }
        files.onDiscard = { url in
            DispatchQueue.global(qos: .utility).async { target.pusher().discard(url) }
        }
        files.onRetry = { [weak self] in Task { await self?.refresh() } }
        quickShareReceiver.onChange = { [weak self] in self?.quickShare = $0 }
    }

    /// One line for the menu, such as "Quick Share: receiving photo.jpg from Pixel 7 Pro".
    public var quickShareLabel: String {
        switch quickShare {
        case .off: "Quick Share: off"
        case .visible: "Quick Share: visible as \(Host.current().localizedName ?? "this Mac")"
        case .waiting(let device, let summary): "Quick Share: \(device) wants to send \(summary)"
        case .receiving(let device, let summary): "Quick Share: receiving \(summary) from \(device)"
        case .received(let summary): "Quick Share: received \(summary)"
        case .failed(let device, let message): "Quick Share from \(device) failed: \(message)"
        }
    }

    public var phoneLabel: String {
        guard let phone else { return status }
        return "\(phone.model) (\(phone.transport == .usb ? "USB" : "Wi-Fi"))"
    }

    // MARK: - Setup

    private func setUpTools() async {
        do {
            let adbPath = try ToolLocator.find("adb")
            let client = AdbClient(adbPath: adbPath)
            // Before `adb` is set, so no session of this run has a forward yet.
            await client.removeOwnForwards()
            adb = client
            server = ScrcpyServer.locate()
            if server == nil { status = "The phone server is missing. Run make scrcpy-server" }
            // On its own: the keychain may ask the user something first.
            if LinkService.isEnabled() { Task { await setUpLink(adbPath: adbPath) } }
        } catch {
            status = "\(error)"
        }
    }

    public func refresh() async {
        guard let adb else { return }
        do {
            let found = try await locator(adb).locate(readAddress: cableChecks % Self.checksPerAddressRead == 0)
            cableChecks = found.transport == .usb ? cableChecks + 1 : 0
            if !clearedPhone {
                await adb.removeOwnServerFiles(serial: found.serial)
                clearedPhone = true
            }
            let switchedToUsb = phone?.serial != found.serial && found.transport == .usb && phone?.transport == .wifi
            publish(\.phone, found)
            updateTarget()
            // A push over Wi-Fi moves to the cable, about 5 times faster here, and continues
            // from the last finished segment.
            if switchedToUsb, files.isSending { files.restartCurrent() }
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

    private func startClipboardIfNeeded() {
        guard clipboardEnabled, clipboard == nil, let adb, let server, let phone else { return }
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

    private func stopClipboard() {
        clipboard?.stop()
        clipboard = nil
        clipboardSerial = nil
        publish(\.clipboardActive, false)
    }

    // MARK: - File transfers

    /// Files dropped on any mirror window. They go to the phone's Download folder in order.
    public func send(_ urls: [URL]) {
        updateTarget()
        let (folders, sendable) = Self.splitFolders(urls)
        files.enqueue(sendable)
        // After the drop finishes: an alert inside it would hold up the app the drag came from.
        if !folders.isEmpty { Task { Self.explainFolders(folders) } }
    }

    public func stopSending() { files.cancelAll() }

    private func transferChanged(_ event: FileDropQueue.Event) {
        transferClear?.cancel()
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

    private func updateTarget() {
        guard let phone else { return }
        let limited = phone.transport == .wifi && !windows.isEmpty
        target.set(serial: phone.serial, limit: limited ? Self.wifiPushLimitWithMirror : nil)
    }

    /// Short menu bar title while sending, such as "42%". The menu bar item draws it at a
    /// fixed width, so the icons beside it stay put while the number changes.
    public var transferBadge: String? {
        if case .progress(let status) = transfer { return Self.percent(status.fraction) }
        return nil
    }

    /// "  4%", " 42%", "100%": padded with figure spaces (U+2007, as wide as a digit) so the
    /// title keeps one width from 0 to 100.
    static func percent(_ fraction: Double) -> String {
        let digits = String(Int((fraction * 100).rounded(.down)).clamped(to: 0...100))
        return String(repeating: "\u{2007}", count: 3 - digits.count) + digits + "%"
    }

    /// File name cut in the middle to 32 characters, keeping the extension. A long name made
    /// the whole menu as wide as the screen (hand test).
    static func short(_ name: String, limit: Int = 32) -> String {
        guard name.count > limit else { return name }
        let tail = 12
        return "\(name.prefix(limit - tail - 1))…\(name.suffix(tail))"
    }

    /// Menu line for the transfer, or nil when there is nothing to show.
    public var transferLabel: String? {
        switch transfer {
        case .idle: return nil
        case .progress(let s):
            let more = s.queued > 0 ? " (+\(s.queued) more)" : ""
            let via = phone?.transport == .usb ? "USB" : "Wi-Fi"
            return "Sending \(Self.short(s.fileName))\(more): \(Self.bytes(s.sent)) of \(Self.bytes(s.total)) over \(via)"
        case .finished(let name, let remotePath):
            let saved = (remotePath as NSString).lastPathComponent
            let renamed = saved == name ? "" : " as \(Self.short(saved))"
            return "\(Self.short(name)) is in Download on the phone\(renamed)"
        case .failed(let name, let message): return "\(Self.short(name)) not sent: \(message)"
        case .stopped(let name): return "Stopped sending \(Self.short(name))"
        }
    }

    public var isSending: Bool { if case .progress = transfer { true } else { false } }

    static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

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
        // The link can reach a phone that adb does not see.
        let away = session.map { _ in PhoneEndpoint(serial: "", transport: .wifi, model: linkModel ?? "Phone") }
        guard let phone = phone ?? away, let server, let adb else { return }
        let mode: MirrorMode = kind == .panelOff ? .panelOff : .defaultDesk
        let window = MirrorWindowController(phone: phone, adbPath: adb.adbPath, serverPath: server.path, mode: mode, app: app,
                                            session: session)
        window.onOpenAppWindow = { [weak self] in self?.openAppWindow($0) }
        window.onClose = { [weak self] in
            self?.windows[kind] = nil
            self?.openWindows.remove(kind)
            self?.updateTarget()
        }
        window.onStatus = { [weak self] in self?.status = $0 }
        window.onDropFiles = { [weak self] in self?.send($0) }
        // The stream broke (cable pulled, Wi-Fi dropped): look for the phone now rather than
        // at the next 5 s check. `refresh` hands the endpoint to the window.
        window.onLost = { [weak self] in
            self?.restartLostWindows()
            Task { await self?.refresh() }
        }
        windows[kind] = window
        openWindows.insert(kind)
        updateTarget()
        window.show()
    }

    public func shutdown() {
        refreshTask?.cancel()
        windows.values.forEach { $0.close() }
        files.cancelAll()
        stopClipboard()
        linkWatcher?.cancel()
        link?.stopNow()
        adb?.removeOwnForwardsNow()
    }
}
