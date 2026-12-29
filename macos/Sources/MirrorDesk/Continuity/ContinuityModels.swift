import Foundation
import MirrorLink

/// A mirrored phone alert, incoming call or Live Update parsed from link 1.18.
public struct PhoneNoticeItem: Identifiable, Equatable, Sendable {
    public var id: String { key }
    public let key: String
    public let app: String
    public let appLabel: String
    public let title: String
    public let text: String
    public let timestamp: Date
    public let kind: NotificationKind
    public let isClearable: Bool
    public let replyLabel: String?
    public let actions: [String]
    public let liveStatus: String
    public let progress: Int?
    public let chronometerEnd: Date?
    public let accentColor: UInt32
    public let icon: Data
    public let isRedacted: Bool
    /// The phone itself made no sound for it.
    public let isQuiet: Bool
    public let otp: OTPEvent?

    public init(message: PhoneNotification, otp: OTPEvent? = nil) {
        key = message.key
        app = message.app
        appLabel = message.appLabel.isEmpty ? message.app : message.appLabel
        title = message.title
        text = message.text
        timestamp = Date(timeIntervalSince1970: Double(message.timestampMs) / 1000.0)
        kind = message.kind
        isClearable = message.clearable
        replyLabel = message.replyLabel.isEmpty ? nil : message.replyLabel
        actions = message.actions
            .split(separator: "\n", omittingEmptySubsequences: true)
            .prefix(3)
            .map(String.init)
        liveStatus = message.liveStatus
        progress = message.progress <= 100 ? Int(message.progress) : nil
        chronometerEnd = message.chronometerEndMs > 0
            ? Date(timeIntervalSince1970: Double(message.chronometerEndMs) / 1000.0)
            : nil
        accentColor = message.accentColor
        icon = message.icon
        isRedacted = message.redacted
        isQuiet = message.quiet
        self.otp = otp
    }

    func saysTheSame(as other: PhoneNoticeItem) -> Bool {
        title == other.title && text == other.text && isRedacted == other.isRedacted
    }
}

/// Active media session on the phone.
public struct NowPlayingItem: Equatable, Sendable {
    public let isPlaying: Bool
    public let app: String
    public let appLabel: String
    public let title: String
    public let artist: String
    public let album: String
    public let duration: TimeInterval
    public private(set) var position: TimeInterval
    public let artwork: Data
    private(set) var receivedAt = Date()

    public init(message: NowPlaying) {
        isPlaying = message.playing
        app = message.app
        appLabel = message.appLabel.isEmpty ? message.app : message.appLabel
        title = message.title
        artist = message.artist
        album = message.album
        duration = Double(message.durationMs) / 1000.0
        position = Double(message.positionMs) / 1000.0
        artwork = message.artwork
    }

    /// It goes on while the song plays.
    func position(at now: Date) -> TimeInterval {
        let place = position + (isPlaying ? max(0, now.timeIntervalSince(receivedAt)) : 0)
        return duration > 0 ? min(place, duration) : place
    }

    /// A live programme has no length, and no place to go to.
    var canSeek: Bool { duration > 0 }

    /// The user moved it on the Mac.
    func moved(to place: TimeInterval) -> NowPlayingItem {
        var item = self
        (item.position, item.receivedAt) = (min(max(0, place), duration), Date())
        return item
    }

    public var subtitle: String {
        if !artist.isEmpty && !album.isEmpty { return "\(artist) - \(album)" }
        if !artist.isEmpty { return artist }
        return appLabel
    }
}

/// Active incoming call on the phone, shown as a Liquid Glass banner on the Mac.
public struct IncomingCallItem: Identifiable, Equatable, Sendable {
    public var id: String { key }
    public let key: String
    public let caller: String
    public let subtitle: String
    public let app: String
    public let appLabel: String
    public let timestamp: Date
    public let icon: Data

    init(_ update: LiveUpdateItem) {
        (key, caller, subtitle, app, appLabel) = (update.key, update.title, update.text, update.app, update.appLabel)
        (timestamp, icon) = (Date(), update.icon)
    }

    public init(notice: PhoneNoticeItem) {
        key = notice.key
        caller = notice.title.isEmpty ? notice.appLabel : notice.title
        subtitle = notice.text
        app = notice.app
        appLabel = notice.appLabel
        timestamp = notice.timestamp
        icon = notice.icon
    }
}

/// An Android Live Update shown as a compact pill in the Mac menu bar.
public struct LiveUpdateItem: Identifiable, Equatable, Sendable {
    public var id: String { key }
    public let key: String
    public let app: String
    public let appLabel: String
    public let title: String
    public let text: String
    public let liveStatus: String
    public let progress: Int?
    public let chronometerEnd: Date?
    public let accentColor: UInt32
    public let actions: [String]
    public let icon: Data
    /// A call that somebody took or made on the phone.
    let isCall: Bool

    public init(notice: PhoneNoticeItem) {
        isCall = notice.kind == .ongoingCall
        key = notice.key
        app = notice.app
        appLabel = notice.appLabel
        title = notice.title.isEmpty ? notice.appLabel : notice.title
        text = notice.text
        liveStatus = notice.liveStatus.isEmpty ? (notice.progress.map { "\($0)%" } ?? notice.title) : notice.liveStatus
        progress = notice.progress
        chronometerEnd = notice.chronometerEnd
        accentColor = notice.accentColor
        actions = notice.actions
        icon = notice.icon
    }

    /// The status beside the title in the open sheet. Nil when a line there says the same.
    func badge(at now: Date = Date()) -> String? {
        let status = pillText(at: now)
        return status.isEmpty || title.hasPrefix(status) || text.hasPrefix(status) ? nil : status
    }

    /// Concise text for the menu bar pill (timer countdown when active, otherwise short status).
    public func pillText(at now: Date = Date()) -> String {
        if let end = chronometerEnd {
            let remaining = Int(end.timeIntervalSince(now).rounded())
            if remaining > 0 && remaining < 86_400 {
                let hours = remaining / 3600
                let mins = (remaining % 3600) / 60
                let secs = remaining % 60
                if hours > 0 { return String(format: "%d:%02d:%02d", hours, mins, secs) }
                return String(format: "%d:%02d", mins, secs)
            }
        }
        if !liveStatus.isEmpty { return liveStatus }
        if let progress { return "\(progress)%" }
        return String(title.prefix(16))
    }
}

/// One phone app row in Settings > Notifications, sorted by most frequent.
public struct NotificationAppRecord: Identifiable, Equatable, Codable, Sendable {
    public var id: String { packageName }
    public let packageName: String
    public var label: String
    public var count: Int
    public var isMuted: Bool

    public init(packageName: String, label: String, count: Int, isMuted: Bool) {
        self.packageName = packageName
        self.label = label
        self.count = count
        self.isMuted = isMuted
    }
}
