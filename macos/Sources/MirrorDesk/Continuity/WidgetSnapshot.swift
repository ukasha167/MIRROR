import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Shared snapshot read by the macOS Battery Widget extension (`MirrorWidget`).
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var phoneName: String?
    public var state: String
    public var battery: Int?
    public var isCharging: Bool
    public var batteryIsOld: Bool?
    public var nowPlayingTitle: String?
    public var nowPlayingArtist: String?
    public var isPlaying: Bool
    public var liveUpdateTitle: String?
    public var liveUpdateStatus: String?
    public var updatedAt: Date

    public init(
        phoneName: String? = nil,
        state: String = "",
        battery: Int? = nil,
        isCharging: Bool = false,
        nowPlayingTitle: String? = nil,
        nowPlayingArtist: String? = nil,
        isPlaying: Bool = false,
        liveUpdateTitle: String? = nil,
        liveUpdateStatus: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.phoneName = phoneName
        self.state = state
        self.battery = battery
        self.isCharging = isCharging
        self.nowPlayingTitle = nowPlayingTitle
        self.nowPlayingArtist = nowPlayingArtist
        self.isPlaying = isPlaying
        self.liveUpdateTitle = liveUpdateTitle
        self.liveUpdateStatus = liveUpdateStatus
        self.updatedAt = updatedAt
    }
}

/// Persists `WidgetSnapshot` atomically inside Mirror's Application Support folder so the
/// WidgetKit extension stays in sync without network or background daemons.
public struct WidgetSnapshotStore: Sendable {
    public static let fileName = "widget-state.json"
    public static let standard = WidgetSnapshotStore(folder: SavedLook.standard.folder)

    public let folder: URL
    private var file: URL { folder.appendingPathComponent(Self.fileName) }

    public init(folder: URL) { self.folder = folder }

    public func load() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: file), data.count <= 65_536 else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Writes only news. macOS counts how often an app reloads its widgets.
    public func save(_ new: WidgetSnapshot, reloadWidget: Bool = true) {
        var snapshot = new
        if let old = load() {
            // The phone tells its charge only while it is shown. The last one stays, marked as old.
            if snapshot.battery == nil, old.phoneName == new.phoneName, new.phoneName != nil {
                (snapshot.battery, snapshot.isCharging, snapshot.batteryIsOld) = (old.battery, false, old.battery != nil)
            }
            var same = old
            same.updatedAt = snapshot.updatedAt
            if same == snapshot { return }
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            if reloadWidget, Bundle.main.bundleURL.pathExtension == "app" {
                #if canImport(WidgetKit)
                WidgetCenter.shared.reloadAllTimelines()
                #endif
            }
        } catch {}
    }

    public func clear(reloadWidget: Bool = true) {
        try? FileManager.default.removeItem(at: file)
        if reloadWidget, Bundle.main.bundleURL.pathExtension == "app" {
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }
}
