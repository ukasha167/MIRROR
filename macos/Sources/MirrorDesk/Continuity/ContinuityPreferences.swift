import Combine
import Foundation

/// Persists notification, OTP, call banner, Live Updates and Now Playing settings,
/// plus per-app frequency counts so Settings > Notifications groups apps by most frequent.
@MainActor
public final class ContinuityPreferences: ObservableObject {
    public static let notificationsKey = "Continuity.notifications"
    public static let otpHelperKey = "Continuity.otpHelper"
    public static let callBannerKey = "Continuity.callBanner"
    static let callRingKey = "Continuity.callRing"
    public static let liveUpdatesKey = "Continuity.liveUpdates"
    public static let nowPlayingKey = "Continuity.nowPlaying"
    public static let appRecordsKey = "Continuity.appRecords"

    public static let allKeys = [
        notificationsKey, otpHelperKey, callBannerKey, callRingKey, liveUpdatesKey, nowPlayingKey, appRecordsKey,
    ]

    private let defaults: UserDefaults

    @Published public var notificationsEnabled: Bool {
        didSet { defaults.set(notificationsEnabled, forKey: Self.notificationsKey) }
    }
    @Published public var otpHelperEnabled: Bool {
        didSet { defaults.set(otpHelperEnabled, forKey: Self.otpHelperKey) }
    }
    @Published public var callBannerEnabled: Bool {
        didSet { defaults.set(callBannerEnabled, forKey: Self.callBannerKey) }
    }
    @Published var callRingEnabled: Bool {
        didSet { defaults.set(callRingEnabled, forKey: Self.callRingKey) }
    }
    @Published public var liveUpdatesEnabled: Bool {
        didSet { defaults.set(liveUpdatesEnabled, forKey: Self.liveUpdatesKey) }
    }
    @Published public var nowPlayingEnabled: Bool {
        didSet { defaults.set(nowPlayingEnabled, forKey: Self.nowPlayingKey) }
    }
    @Published private(set) var records: [String: NotificationAppRecord]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        notificationsEnabled = defaults.object(forKey: Self.notificationsKey) as? Bool ?? true
        otpHelperEnabled = defaults.object(forKey: Self.otpHelperKey) as? Bool ?? true
        callBannerEnabled = defaults.object(forKey: Self.callBannerKey) as? Bool ?? true
        callRingEnabled = defaults.object(forKey: Self.callRingKey) as? Bool ?? true
        liveUpdatesEnabled = defaults.object(forKey: Self.liveUpdatesKey) as? Bool ?? true
        nowPlayingEnabled = defaults.object(forKey: Self.nowPlayingKey) as? Bool ?? true
        records = Self.loadRecords(from: defaults)
    }

    /// Apps sorted by most frequent first, then alphabetically.
    public var sortedApps: [NotificationAppRecord] {
        records.values.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending
        }
    }

    public func isAllowed(package: String) -> Bool {
        guard notificationsEnabled else { return false }
        return records[package]?.isMuted != true
    }

    func knows(_ package: String) -> Bool { records[package] != nil }

    public func recordSeen(package: String, label: String) {
        guard !package.isEmpty else { return }
        let cleanLabel = label.isEmpty ? package : label
        if var existing = records[package] {
            existing.count += 1
            existing.label = cleanLabel
            records[package] = existing
        } else {
            records[package] = NotificationAppRecord(packageName: package, label: cleanLabel, count: 1, isMuted: false)
        }
        saveRecords()
    }

    public func setAllowed(_ allowed: Bool, for package: String) {
        guard var existing = records[package] else { return }
        existing.isMuted = !allowed
        records[package] = existing
        saveRecords()
    }

    public func allowAll() {
        for key in records.keys { records[key]?.isMuted = false }
        saveRecords()
    }

    public func muteAll() {
        for key in records.keys { records[key]?.isMuted = true }
        saveRecords()
    }

    public func reset() {
        Self.allKeys.forEach(defaults.removeObject)
        notificationsEnabled = true
        otpHelperEnabled = true
        callBannerEnabled = true
        callRingEnabled = true
        liveUpdatesEnabled = true
        nowPlayingEnabled = true
        records = [:]
    }

    public func forgetPhoneApps() {
        records = [:]
        defaults.removeObject(forKey: Self.appRecordsKey)
    }

    private func saveRecords() {
        if let data = try? JSONEncoder().encode(Array(records.values)) {
            defaults.set(data, forKey: Self.appRecordsKey)
        }
    }

    private static func loadRecords(from defaults: UserDefaults) -> [String: NotificationAppRecord] {
        guard let data = defaults.data(forKey: appRecordsKey),
              let list = try? JSONDecoder().decode([NotificationAppRecord].self, from: data) else { return [:] }
        return Dictionary(list.map { ($0.packageName, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
