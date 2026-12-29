import AppKit
import Combine
import Foundation
import MirrorLink

/// Coordinates mirrored phone notifications, inline replies, two-way dismiss, OTP extraction,
/// Now Playing, incoming call banners, and Live Updates in the menu bar.
@MainActor
public final class ContinuityCenter: ObservableObject {
    public let preferences: ContinuityPreferences
    private let notifications: any NotificationDelivery
    private let nowPlayingSink: any NowPlayingSink
    private let otpExtractor: OTPExtractor
    private let copyToPasteboard: (String) -> Void
    private let now: () -> Date

    @Published public private(set) var alerts: [PhoneNoticeItem] = []
    @Published public private(set) var nowPlaying: NowPlayingItem?
    @Published public private(set) var incomingCall: IncomingCallItem? {
        didSet { if incomingCall?.key != oldValue?.key { ringForCall() } }
    }
    let calls: MacCalls
    private let ring: any CallRinging
    @Published public private(set) var liveUpdates: [LiveUpdateItem] = []
    @Published public private(set) var activeOTP: OTPEvent?

    /// Sends link 1.18 messages over `ShareCenter`'s sessionless control channel.
    public var send: ([any LinkPayload]) -> Void = { _ in } { didSet { calls.send = send } }
    /// Opens Mirror's window and navigates to the notification's app/content.
    public var onOpenNotification: ((String, String) -> Void)?
    /// Opens a notification directly on the phone's own screen (Spike S6 fallback for redacted OTPs).
    public var onOpenOnPhone: ((String) -> Void)?
    /// Called whenever continuity state changes (used by DockModel and WidgetSnapshot).
    public var onStateChange: (() -> Void)?

    /// Older than this comes from the list after a connection, not from a moment ago.
    private static let freshSeconds: TimeInterval = 60
    /// Keys that the phone listed since the connection. Nil when the list is complete.
    private var listed: Set<String>?
    /// The user has declined or silenced this one, and the phone goes on to change its notification.
    private var answeredCall: String?
    /// When the user last clicked or typed in the phone's window.
    var lastInput: Date?
    /// A call that starts this soon after it was made or taken in the window on the Mac.
    private static let inputSeconds: TimeInterval = 5
    private var otpExpiryTask: Task<Void, Never>?
    private var prefWatchers: [AnyCancellable] = []

    public convenience init() { self.init(preferences: ContinuityPreferences()) }

    init(
        preferences: ContinuityPreferences = ContinuityPreferences(),
        notifications: any NotificationDelivery = SystemNotificationDelivery(),
        nowPlayingSink: any NowPlayingSink = SystemNowPlayingSink(),
        calls: MacCalls = MacCalls(),
        ring: any CallRinging = CallRing(),
        otpExtractor: OTPExtractor = OTPExtractor(),
        copyToPasteboard: @escaping (String) -> Void = { code in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code, forType: .string)
        },
        now: @escaping () -> Date = Date.init
    ) {
        self.preferences = preferences
        self.notifications = notifications
        self.nowPlayingSink = nowPlayingSink
        (self.calls, self.ring) = (calls, ring)
        self.otpExtractor = otpExtractor
        self.copyToPasteboard = copyToPasteboard
        self.now = now

        notifications.onResponse = { [weak self] response in self?.handleUserResponse(response) }
        nowPlayingSink.onCommand = { [weak self] action in self?.sendMedia(action) }
        nowPlayingSink.onSeek = { [weak self] in self?.seekMedia(to: $0) }

        preferences.$nowPlayingEnabled.dropFirst().sink { [weak self] enabled in
            guard let self else { return }
            self.nowPlayingSink.update(enabled ? self.nowPlaying : nil)
            self.onStateChange?()
        }.store(in: &prefWatchers)

        preferences.$liveUpdatesEnabled.dropFirst().sink { [weak self] _ in
            self?.onStateChange?()
        }.store(in: &prefWatchers)

        preferences.$callBannerEnabled.dropFirst().sink { [weak self] enabled in
            if !enabled { self?.incomingCall = nil }
            self?.onStateChange?()
        }.store(in: &prefWatchers)
    }

    // MARK: - Link lifecycle

    public func connected() {
        listed = []
        send([WatchContinuity(on: true)])
        calls.connected()
    }

    public func disconnected() {
        listed = nil
        answeredCall = nil
        calls.disconnected()
        nowPlaying = nil
        nowPlayingSink.update(nil)
        incomingCall = nil
        liveUpdates = []
        onStateChange?()
    }

    public func forget() {
        disconnected()
        alerts = []
        activeOTP = nil
        otpExpiryTask?.cancel()
        notifications.removeAll()
        preferences.forgetPhoneApps()
        onStateChange?()
    }

    // MARK: - Incoming link 1.18 messages

    public func received(_ message: LinkMessage) {
        switch message {
        case .phoneNotification(let notice):
            handlePosted(notice)
        case .notificationRemoved(let removed):
            handleRemoved(key: removed.key)
        case .nowPlaying(let media):
            handleNowPlaying(media)
            endList()
        case .callState(let state): calls.received(state.phase)
        case .callerVoice(let voice): calls.heard(voice.pcm)
        default:
            break
        }
    }

    /// The phone ends its list with what plays. What it did not list went away while the Mac was not there.
    private func endList() {
        guard let listed else { return }
        self.listed = nil
        alerts.removeAll { !listed.contains($0.key) }
        liveUpdates.removeAll { !listed.contains($0.key) }
        if let call = incomingCall, !listed.contains(call.key) { incomingCall = nil }
        notifications.keepOnly(Set(alerts.map(\.key)))
        onStateChange?()
    }

    private func handlePosted(_ raw: PhoneNotification) {
        let combinedText = [raw.title, raw.text].filter { !$0.isEmpty }.joined(separator: " ")
        let isFresh = now().timeIntervalSince1970 - Double(raw.timestampMs) / 1000 < Self.freshSeconds
        let otp = raw.redacted || !isFresh || raw.kind != .alert || !preferences.otpHelperEnabled ? nil : otpExtractor.extractOTP(from: combinedText, receivedAt: now())
        let item = PhoneNoticeItem(message: raw, otp: otp)
        listed?.insert(item.key)
        // The phone keeps the key when a call is answered.
        if item.kind != .call, incomingCall?.key == item.key { incomingCall = nil }
        if item.kind != .liveUpdate, item.kind != .ongoingCall { liveUpdates.removeAll { $0.key == item.key } }

        switch item.kind {
        case .call:
            guard preferences.callBannerEnabled, answeredCall != item.key, calls.active == nil else { return }
            incomingCall = IncomingCallItem(notice: item)
            onStateChange?()

        case .liveUpdate:
            upsertLiveUpdate(LiveUpdateItem(notice: item))
            onStateChange?()

        case .ongoingCall:
            let isNew = listed == nil && !liveUpdates.contains { $0.key == item.key }
            let update = LiveUpdateItem(notice: item)
            upsertLiveUpdate(update)
            if isNew, calls.active == nil, let lastInput, now().timeIntervalSince(lastInput) < Self.inputSeconds { talkHere(update) }
            onStateChange?()

        case .alert:
            let old = alerts.first { $0.key == item.key }
            let isRepeat = old?.saysTheSame(as: item) ?? false
            if isRepeat, old?.timestamp == item.timestamp { return }
            if isFresh || !preferences.knows(item.app) { preferences.recordSeen(package: item.app, label: item.appLabel) }
            upsertAlert(item)
            // Two apps may tell the same code, and a mail app is often silent.
            let isNews = otp != nil && activeOTP?.code != otp?.code
            if let otp, isNews { showOTP(otp) }
            if isNews || preferences.isAllowed(package: item.app) {
                notifications.deliver(item, quietly: isRepeat || !isFresh || (otp == nil ? item.isQuiet : !isNews))
            }
            onStateChange?()
        }
    }

    private func handleRemoved(key: String) {
        alerts.removeAll { $0.key == key }
        notifications.remove(key: key)
        if incomingCall?.key == key { incomingCall = nil }
        if answeredCall == key { answeredCall = nil }
        liveUpdates.removeAll { $0.key == key }
        calls.removed(key) { [weak self] in
            guard let self, let app = calls.active?.call.app else { return false }
            return liveUpdates.contains { $0.isCall && $0.app == app }
        }
        onStateChange?()
    }

    private func handleNowPlaying(_ raw: NowPlaying) {
        guard raw.active, !raw.title.isEmpty else {
            nowPlaying = nil
            nowPlayingSink.update(nil)
            onStateChange?()
            return
        }
        let item = NowPlayingItem(message: raw)
        nowPlaying = item
        nowPlayingSink.update(preferences.nowPlayingEnabled ? item : nil)
        onStateChange?()
    }

    private func upsertAlert(_ item: PhoneNoticeItem) {
        if let idx = alerts.firstIndex(where: { $0.key == item.key }) {
            alerts[idx] = item
        } else {
            alerts.insert(item, at: 0)
            if alerts.count > 50 { alerts.removeLast(alerts.count - 50) }
        }
    }

    private func upsertLiveUpdate(_ item: LiveUpdateItem) {
        if let idx = liveUpdates.firstIndex(where: { $0.key == item.key }) {
            liveUpdates[idx] = item
        } else {
            liveUpdates.append(item)
            if liveUpdates.count > 4 { liveUpdates.removeFirst() }
        }
    }

    private func showOTP(_ otp: OTPEvent) {
        activeOTP = otp
        otpExpiryTask?.cancel()
        let remaining = otp.remainingSeconds(at: now())
        otpExpiryTask = Task { [weak self] in
            if remaining > 0 {
                try? await Task.sleep(for: .seconds(remaining))
            }
            guard !Task.isCancelled else { return }
            if self?.activeOTP?.id == otp.id {
                self?.activeOTP = nil
                self?.onStateChange?()
            }
        }
    }

    // MARK: - Outgoing user actions

    public func reply(key: String, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !trimmed.isEmpty else { return }
        send([NotificationReply(key: key, text: trimmed)])
    }

    public func invokeAction(key: String, index: Int) {
        guard !key.isEmpty, (0...2).contains(index) else { return }
        send([NotificationAction(key: key, index: UInt8(index))])
    }

    public func dismiss(key: String) {
        guard !key.isEmpty else { return }
        alerts.removeAll { $0.key == key }
        notifications.remove(key: key)
        send([DismissNotification(key: key)])
        onStateChange?()
    }

    public func open(key: String, display: UInt32) {
        guard !key.isEmpty else { return }
        send([OpenNotification(key: key, display: display)])
    }

    public func sendMedia(_ action: MediaAction) {
        send([MediaCommand(action: action)])
    }

    /// The Mac shows the new place at once. The phone's next news corrects it.
    func seekMedia(to place: TimeInterval) {
        guard place.isFinite, let song = nowPlaying, song.canSeek else { return }
        let moved = song.moved(to: place)
        send([SeekMedia(positionMs: UInt64((moved.position * 1000).rounded()))])
        nowPlaying = moved
        nowPlayingSink.update(preferences.nowPlayingEnabled ? moved : nil)
        onStateChange?()
    }

    public func sendCall(key: String, action: CallAction) {
        guard !key.isEmpty else { return }
        send([CallCommand(key: key, action: action)])
        answeredCall = key
        if incomingCall?.key == key {
            incomingCall = nil
            onStateChange?()
        }
    }

    func answer(_ call: IncomingCallItem) {
        answeredCall = call.key
        calls.answer(call)
        incomingCall = nil
        onStateChange?()
    }

    /// Brings a call that runs on the phone to the Mac's microphone and speakers.
    func talkHere(_ update: LiveUpdateItem) { calls.answer(IncomingCallItem(update)) }

    private func ringForCall() {
        if incomingCall != nil, preferences.callRingEnabled { ring.start() } else { ring.stop() }
    }

    public func copyOTP(_ event: OTPEvent) {
        copyToPasteboard(event.code)
    }

    public func dismissOTP() {
        otpExpiryTask?.cancel()
        activeOTP = nil
        onStateChange?()
    }

    private func handleUserResponse(_ response: NotificationUserResponse) {
        switch response {
        case .open(let key, let app):
            onOpenNotification?(key, app)
        case .reply(let key, let text):
            reply(key: key, text: text)
        case .action(let key, let index):
            invokeAction(key: key, index: index)
        case .dismiss(let key):
            dismiss(key: key)
        case .copyOTP(let code):
            copyToPasteboard(code)
            dismissOTP()
        case .openOnPhone(let key):
            if let onOpenOnPhone {
                onOpenOnPhone(key)
            } else {
                open(key: key, display: 0)
            }
        }
    }
}
