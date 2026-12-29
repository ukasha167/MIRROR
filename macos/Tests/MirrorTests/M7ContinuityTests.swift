import AppKit
import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// Unit tests for M7: Notifications, inline reply, actions, two-way dismiss, OTP extraction & redaction,
/// Now Playing + media keys, incoming call banner and Live Updates. M7SystemTests has the rest.
@MainActor
@Suite("M7 continuity", .timeLimit(.minutes(1)))
struct M7ContinuityTests {
    private final class FakeDelivery: NotificationDelivery {
        var onResponse: ((NotificationUserResponse) -> Void)?
        var delivered: [PhoneNoticeItem] = []
        var removedKeys: [String] = []
        var removedAll = false

        func requestAuthorizationIfNeeded() {}
        var quiet: [Bool] = []
        var kept: Set<String>?
        func deliver(_ item: PhoneNoticeItem, quietly: Bool) {
            delivered.append(item)
            quiet.append(quietly)
        }
        func keepOnly(_ keys: Set<String>) { kept = keys }
        func remove(key: String) { removedKeys.append(key) }
        func removeAll() { removedAll = true }
    }

    private final class FakeNowPlaying: NowPlayingSink {
        var onCommand: ((MediaAction) -> Void)?
        var onSeek: ((TimeInterval) -> Void)?
        var updates: [NowPlayingItem?] = []

        func update(_ item: NowPlayingItem?) { updates.append(item) }
    }

    private func makePreferences() throws -> ContinuityPreferences {
        let suite = "mirror-m7-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return ContinuityPreferences(defaults: defaults)
    }

    private func sampleNotification(
        key: String = "0|com.whatsapp|1",
        app: String = "com.whatsapp",
        appLabel: String = "WhatsApp",
        title: String = "Alice",
        text: String = "See you soon",
        kind: NotificationKind = .alert,
        replyLabel: String = "Reply",
        actions: String = "Mark read\nMute",
        liveStatus: String = "",
        progress: UInt8 = 255,
        chronometerEndMs: UInt64 = 0,
        redacted: Bool = false,
        quiet: Bool = false,
        age: TimeInterval = 0
    ) -> PhoneNotification {
        PhoneNotification(
            key: key, app: app, appLabel: appLabel, title: title, text: text,
            timestampMs: UInt64((Date().timeIntervalSince1970 - age) * 1000), kind: kind, clearable: true,
            replyLabel: replyLabel, actions: actions, liveStatus: liveStatus,
            progress: progress, chronometerEndMs: chronometerEndMs,
            accentColor: 0xFF007AFF, icon: Data([1, 2, 3]), redacted: redacted, quiet: quiet
        )
    }

    @Test("Notifications deliver, support inline reply, custom actions, click-to-open and two-way dismiss")
    func notificationLifecycle() throws {
        let prefs = try makePreferences()
        let delivery = FakeDelivery()
        let media = FakeNowPlaying()
        var sent: [LinkMessage] = []
        var opened: (String, String)?

        let center = ContinuityCenter(preferences: prefs, notifications: delivery, nowPlayingSink: media, ring: SilentRing())
        center.send = { payloads in
            for payload in payloads {
                if let msg = try? FrameReader.decodeOne(payload) { sent.append(msg) }
            }
        }
        center.onOpenNotification = { opened = ($0, $1) }

        center.connected()
        #expect(sent.last == .watchContinuity(WatchContinuity(on: true)))

        let notice = sampleNotification()
        center.received(.phoneNotification(notice))
        #expect(center.alerts.count == 1)
        #expect(delivery.delivered.count == 1)
        #expect(delivery.delivered[0].replyLabel == "Reply")
        #expect(delivery.delivered[0].actions == ["Mark read", "Mute"])

        // Inline reply
        delivery.onResponse?(.reply(key: notice.key, text: "On my way"))
        #expect(sent.last == .notificationReply(NotificationReply(key: notice.key, text: "On my way")))

        // Action button
        delivery.onResponse?(.action(key: notice.key, index: 1))
        #expect(sent.last == .notificationAction(NotificationAction(key: notice.key, index: 1)))

        // Click to open
        delivery.onResponse?(.open(key: notice.key, app: notice.app))
        #expect(opened?.0 == notice.key && opened?.1 == notice.app)

        // Two-way dismiss from Mac -> phone
        delivery.onResponse?(.dismiss(key: notice.key))
        #expect(sent.last == .dismissNotification(DismissNotification(key: notice.key)))
        #expect(center.alerts.isEmpty)

        // Two-way dismiss from phone -> Mac
        center.received(.phoneNotification(notice))
        center.received(.notificationRemoved(NotificationRemoved(key: notice.key)))
        #expect(center.alerts.isEmpty && delivery.removedKeys.contains(notice.key))
    }

    @Test("Per-app notification switches sort by most frequent and mute delivery")
    func perAppPreferences() throws {
        let prefs = try makePreferences()
        let delivery = FakeDelivery()
        let center = ContinuityCenter(preferences: prefs, notifications: delivery, nowPlayingSink: FakeNowPlaying(), ring: SilentRing())

        center.received(.phoneNotification(sampleNotification(key: "a1", app: "com.mail", appLabel: "Mail")))
        center.received(.phoneNotification(sampleNotification(key: "w1", app: "com.whatsapp", appLabel: "WhatsApp")))
        center.received(.phoneNotification(sampleNotification(key: "w2", app: "com.whatsapp", appLabel: "WhatsApp")))

        #expect(prefs.sortedApps.map(\.packageName) == ["com.whatsapp", "com.mail"])
        #expect(prefs.sortedApps.first?.count == 2)

        prefs.setAllowed(false, for: "com.whatsapp")
        delivery.delivered.removeAll()
        center.received(.phoneNotification(sampleNotification(key: "w3", app: "com.whatsapp", appLabel: "WhatsApp")))
        #expect(delivery.delivered.isEmpty)

        prefs.allowAll()
        center.received(.phoneNotification(sampleNotification(key: "w4", app: "com.whatsapp", appLabel: "WhatsApp")))
        #expect(delivery.delivered.count == 1)
    }

    @Test("OTP codes extract for one-click copy and redacted OTPs fall back to Open on Phone")
    func otpExtractionAndRedaction() throws {
        let prefs = try makePreferences()
        let delivery = FakeDelivery()
        var copiedCode: String?
        var openPhoneKey: String?

        let center = ContinuityCenter(
            preferences: prefs,
            notifications: delivery,
            nowPlayingSink: FakeNowPlaying(),
            ring: SilentRing(),
            copyToPasteboard: { copiedCode = $0 }
        )
        center.onOpenOnPhone = { openPhoneKey = $0 }

        // Clear OTP arrives -> extracted and ready to copy.
        let otpMsg = sampleNotification(
            key: "otp1", app: "com.google.android.apps.messaging", appLabel: "Messages",
            title: "GitHub", text: "Your GitHub verification code is 482910"
        )
        center.received(.phoneNotification(otpMsg))
        #expect(center.activeOTP?.code == "482910")
        #expect(delivery.delivered.last?.otp?.code == "482910")
        #expect(OTPPanelCard.grouped("482910") == "482 910")

        delivery.onResponse?(.copyOTP(code: "482910"))
        #expect(copiedCode == "482910" && center.activeOTP == nil)

        // Spike S6 fallback: Android redacts OTP -> no code extracted, offers Open on Phone.
        let redactedMsg = sampleNotification(
            key: "otp2", app: "com.google.android.apps.messaging", appLabel: "Messages",
            title: "Messages", text: "Sensitive notification content hidden", redacted: true
        )
        center.received(.phoneNotification(redactedMsg))
        #expect(center.activeOTP == nil)
        #expect(delivery.delivered.last?.isRedacted == true && delivery.delivered.last?.otp == nil)

        delivery.onResponse?(.openOnPhone(key: "otp2"))
        #expect(openPhoneKey == "otp2")
    }

    @Test("Now Playing updates menu bar state, media keys bridge, calls and Live Updates")
    func mediaCallsAndLiveUpdates() throws {
        let prefs = try makePreferences()
        let delivery = FakeDelivery()
        let media = FakeNowPlaying()
        var sent: [LinkMessage] = []
        let center = ContinuityCenter(preferences: prefs, notifications: delivery, nowPlayingSink: media, ring: SilentRing())
        center.send = { payloads in
            for payload in payloads {
                if let msg = try? FrameReader.decodeOne(payload) { sent.append(msg) }
            }
        }

        // Now Playing
        center.received(.nowPlaying(NowPlaying(
            active: true, playing: true, app: "com.spotify.music", appLabel: "Spotify",
            title: "Midnight City", artist: "M83", album: "Hurry Up", durationMs: 243_000, positionMs: 15_000,
            artwork: Data([0xFF, 0xD8])
        )))
        #expect(center.nowPlaying?.title == "Midnight City")
        #expect(media.updates.last??.artist == "M83")

        // Mac media key -> phone MediaCommand
        media.onCommand?(.next)
        #expect(sent.last == .mediaCommand(MediaCommand(action: .next)))

        // Incoming Call banner
        let callNotice = sampleNotification(
            key: "call1", app: "com.google.android.dialer", appLabel: "Phone",
            title: "Sara", text: "Incoming call", kind: .call
        )
        center.received(.phoneNotification(callNotice))
        #expect(center.incomingCall?.caller == "Sara")
        #expect(delivery.delivered.isEmpty, "calls use the Liquid Glass call banner, not standard alerts")

        center.sendCall(key: "call1", action: .decline)
        #expect(sent.last == .callCommand(CallCommand(key: "call1", action: .decline)))
        #expect(center.incomingCall == nil)

        // Live Update in menu bar
        let futureMs = UInt64((Date().timeIntervalSince1970 + 125) * 1000)
        let liveNotice = sampleNotification(
            key: "live1", app: "com.ubercab", appLabel: "Uber",
            title: "Ride arriving", text: "Silver Prius", kind: .liveUpdate,
            liveStatus: "4 min", progress: 72, chronometerEndMs: futureMs
        )
        center.received(.phoneNotification(liveNotice))
        #expect(center.liveUpdates.count == 1)
        #expect(center.liveUpdates[0].progress == 72)
        #expect(center.liveUpdates[0].pillText().contains(":"))

        center.disconnected()
        #expect(center.nowPlaying == nil && center.liveUpdates.isEmpty && center.incomingCall == nil)
    }

    private func nothingPlays() -> LinkMessage {
        .nowPlaying(NowPlaying(active: false, playing: false, app: "", appLabel: "", title: "", artist: "", album: "",
                               durationMs: 0, positionMs: 0, artwork: Data()))
    }

    @Test("A new connection brings the phone's list without banners, and takes away what is gone")
    func listAfterAConnection() throws {
        let delivery = FakeDelivery()
        let prefs = try makePreferences()
        let center = ContinuityCenter(preferences: prefs, notifications: delivery, nowPlayingSink: FakeNowPlaying(), ring: SilentRing())
        let stays = sampleNotification(key: "stays", age: 600)
        center.connected()
        center.received(.phoneNotification(stays))
        center.received(.phoneNotification(sampleNotification(key: "goes", text: "Your code is 482910", age: 600)))
        center.received(nothingPlays())
        #expect(delivery.quiet == [true, true])
        #expect(center.activeOTP == nil, "an old code is no news")
        #expect(delivery.kept == ["stays", "goes"])

        center.disconnected()
        center.connected()
        center.received(.phoneNotification(stays))
        center.received(nothingPlays())
        #expect(center.alerts.map(\.key) == ["stays"])
        #expect(delivery.delivered.count == 2, "the same notification comes once")
        #expect(delivery.kept == ["stays"])
        #expect(prefs.sortedApps.first?.count == 1)
    }

    @Test("A code comes loudly once, also from a silent mail app, and also from an app without notifications")
    func oneCodeOneNotification() throws {
        let (prefs, delivery) = (try makePreferences(), FakeDelivery())
        let center = ContinuityCenter(preferences: prefs, notifications: delivery, nowPlayingSink: FakeNowPlaying(), ring: SilentRing())
        prefs.setAllowed(false, for: "com.google.android.gm")
        center.received(.phoneNotification(sampleNotification(key: "m", app: "com.google.android.gm", text: "Your code is 482910", quiet: true)))
        center.received(.phoneNotification(sampleNotification(key: "s", app: "sms", text: "482910 is your code")))
        #expect(delivery.quiet == [false, true])
    }

    @Test("What a new connection does not list is gone from the menu bar too")
    func liveUpdatesAfterAConnection() throws {
        let center = ContinuityCenter(preferences: try makePreferences(), notifications: FakeDelivery(), nowPlayingSink: FakeNowPlaying(), ring: SilentRing())
        center.received(.phoneNotification(sampleNotification(key: "call", kind: .ongoingCall)))
        center.received(.phoneNotification(sampleNotification(key: "rings", kind: .call)))
        center.connected()
        center.received(nothingPlays())
        #expect(center.liveUpdates.isEmpty && center.incomingCall == nil)
    }

    @Test("What is silent on the phone is silent on the Mac")
    func quietNotifications() throws {
        let delivery = FakeDelivery()
        let center = ContinuityCenter(preferences: try makePreferences(), notifications: delivery, nowPlayingSink: FakeNowPlaying(), ring: SilentRing())
        center.received(.phoneNotification(sampleNotification(key: "a")))
        center.received(.phoneNotification(sampleNotification(key: "b", quiet: true)))
        #expect(delivery.quiet == [false, true])
    }

    @Test("An answered call takes the banner away, and a silenced one does not bring it back")
    func callBannerEnds() throws {
        let center = ContinuityCenter(preferences: try makePreferences(), notifications: FakeDelivery(), nowPlayingSink: FakeNowPlaying(), ring: SilentRing())
        center.received(.phoneNotification(sampleNotification(key: "c", kind: .call)))
        #expect(center.incomingCall != nil)
        center.received(.phoneNotification(sampleNotification(key: "c", kind: .liveUpdate)))
        #expect(center.incomingCall == nil && center.liveUpdates.count == 1)
        center.received(.notificationRemoved(NotificationRemoved(key: "c")))

        center.received(.phoneNotification(sampleNotification(key: "c", kind: .call)))
        center.sendCall(key: "c", action: .silence)
        center.received(.phoneNotification(sampleNotification(key: "c", kind: .call)))
        #expect(center.incomingCall == nil)
        center.received(.notificationRemoved(NotificationRemoved(key: "c")))
        center.received(.phoneNotification(sampleNotification(key: "c", kind: .call)))
        #expect(center.incomingCall != nil, "the next call rings again")
    }

    @Test("The first Live Update gets its place in the menu bar, and loses it")
    func liveUpdateBarFollows() async throws {
        let center = ContinuityCenter(preferences: try makePreferences(), notifications: FakeDelivery(), nowPlayingSink: FakeNowPlaying(), ring: SilentRing())
        let bar = LiveUpdateBar(continuity: center) { _ in }
        defer { bar.stop() }
        center.received(.phoneNotification(sampleNotification(key: "ride", kind: .liveUpdate, liveStatus: "4 min")))
        for _ in 0..<200 where bar.items.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(bar.items["ride"]?.button?.title.contains("4 min") == true)
        center.received(.notificationRemoved(NotificationRemoved(key: "ride")))
        for _ in 0..<200 where !bar.items.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(bar.items.isEmpty)
    }
}

extension FrameReader {
    static func decodeOne(_ payload: any LinkPayload) throws -> LinkMessage? {
        var bytes = try payload.frame()
        var reader = FrameReader(from: .mac)
        reader.open(.control)
        return try reader.next(from: &bytes)
    }
}
