import CoreGraphics
import CryptoKit
import Foundation

/// Reads and writes `HomeOrder` in the `mirror-home 2` text format from `OrderFile.kt`. New here: `grid <columns> <rows>`
/// says for which page the places are, and `at <place>` before an app or a folder of the grid where it is. A reader that
/// does not know them skips them.
enum HomeOrderFormat {
    private static let header = "mirror-home 2"
    private static let legacyHeader = "mirror-home 1"
    private static let maxComponent = 512
    private static let maxSide = 20
    private static let maxPlace = 10_000

    static func write(_ order: HomeOrder) -> String {
        var lines = [header, "dock"]
        for item in order.dock { append(item, to: &lines) }
        lines.append(order.shape.map { "grid \($0.columns) \($0.rows)" } ?? "grid")
        for item in order.grid {
            if order.shape != nil, let place = order.slots[item.key] { lines.append("at \(place)") }
            append(item, to: &lines)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func append(_ item: HomeItem, to lines: inout [String]) {
        switch item {
        case .app(let id):
            lines.append("app \(id.profile) \(id.component)")
        case .folder(let folder):
            let encoded = folder.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            lines.append("folder \(folder.id) \(encoded)")
            for app in folder.apps { lines.append("in \(app.profile) \(app.component)") }
        }
    }

    /// Nil when the header is unknown. Bad lines are skipped without dropping the rest.
    static func read(_ text: String) -> HomeOrder? {
        var lines = text.split(whereSeparator: \.isNewline).makeIterator()
        guard let first = lines.next().map({ $0.trimmingCharacters(in: .whitespaces) }),
              first == header || first == legacyHeader else { return nil }
        var dock: [HomeItem] = []
        var grid: [HomeItem] = []
        var writesToDock = false
        var inFolder = false
        var (shape, slots, place) = (HomeShape?.none, [String: Int](), Int?.none)

        while let raw = lines.next() {
            let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            guard let kind = parts.first, !kind.isEmpty else { continue }
            if kind == "dock" {
                writesToDock = true
                inFolder = false
                continue
            }
            if kind == "grid" {
                writesToDock = false
                inFolder = false
                if parts.count == 3, let columns = Int(parts[1]), let rows = Int(parts[2]), (1...maxSide).contains(columns), (1...maxSide).contains(rows) {
                    shape = HomeShape(columns: columns, rows: rows)
                }
                continue
            }
            if kind == "at" {
                place = parts.count == 2 ? Int(parts[1]).flatMap { (0..<maxPlace).contains($0) ? $0 : nil } : nil
                inFolder = false
                continue
            }
            if kind == "folder", let folder = readFolder(parts) {
                if writesToDock { dock.append(.folder(folder)) } else { grid.append(.folder(folder)) }
                if !writesToDock { slots[folder.key] = place }
                place = nil
                inFolder = true
                continue
            }
            if (kind == "app" || kind == "in"), let app = readApp(parts) {
                if kind == "in", inFolder {
                    if writesToDock, case .folder(var folder) = dock.last {
                        folder.apps.append(app)
                        dock[dock.count - 1] = .folder(folder)
                    } else if !writesToDock, case .folder(var folder) = grid.last {
                        folder.apps.append(app)
                        grid[grid.count - 1] = .folder(folder)
                    } else if writesToDock {
                        dock.append(.app(app))
                    } else {
                        grid.append(.app(app))
                    }
                } else if writesToDock {
                    dock.append(.app(app))
                } else {
                    grid.append(.app(app))
                    slots[app.key] = place
                    place = nil
                }
                inFolder = inFolder && kind == "in"
                continue
            }
            inFolder = inFolder && kind == "in"
        }

        var order = HomeOrder(dock: dock, grid: grid, slots: shape == nil ? [:] : slots, shape: shape).normalized()
        if first == legacyHeader {
            order.grid = order.grid.filter { if case .folder = $0 { true } else { false } }
        }
        return order
    }

    private static func readApp(_ parts: [String]) -> HomeAppId? {
        guard parts.count == 3, let profile = UInt32(parts[1]), profile <= 10_000 else { return nil }
        let component = parts[2]
        guard component.count <= maxComponent, isSafeComponent(component) else { return nil }
        return HomeAppId(component: component, profile: profile)
    }

    private static func readFolder(_ parts: [String]) -> HomeFolder? {
        guard parts.count >= 2, let id = Int(parts[1]), (0...1_000_000).contains(id) else { return nil }
        let rawName = parts.count >= 3 ? parts[2].replacingOccurrences(of: "+", with: " ") : ""
        let decoded = rawName.removingPercentEncoding ?? rawName
        return HomeFolder(id: id, name: HomeOrder.cleanFolderName(decoded), apps: [])
    }

    private static func isSafeComponent(_ text: String) -> Bool {
        guard let slash = text.firstIndex(of: "/"), slash != text.startIndex,
              slash == text.lastIndex(of: "/"), text.index(after: slash) < text.endIndex else { return false }
        return text.unicodeScalars.allSatisfy { !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.controlCharacters.contains($0) }
    }
}

/// Persists Home order, cached app metadata, and PNG icons inside `SavedLook`'s folder so "Forget This Phone"
/// wipes everything cleanly.
struct HomeStore: Sendable {
    let folder: URL

    private var orderFile: URL { folder.appendingPathComponent("order.txt") }
    private var appsFile: URL { folder.appendingPathComponent("apps.json") }
    private var cornerFile: URL { folder.appendingPathComponent("icon-corner.txt") }
    private var iconsFolder: URL { folder.appendingPathComponent("icons", isDirectory: true) }

    private static let maxOrderBytes = 1 << 20
    private static let maxAppsBytes = 4 << 20
    private static let maxIconBytes = 64 * 1024

    /// An empty folder that nobody else uses.
    static func throwaway() -> HomeStore {
        HomeStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("mirror-home-\(UUID().uuidString)", isDirectory: true))
    }

    /// The user's. Only the real app may use it (see `MirrorWindowController.homeStore`).
    static let standard = HomeStore(folder: SavedLook.standard.folder.appendingPathComponent("home", isDirectory: true))

    func loadOrder() -> HomeOrder? {
        guard let data = try? Data(contentsOf: orderFile), data.count <= Self.maxOrderBytes,
              let text = String(data: data, encoding: .utf8) else { return nil }
        return HomeOrderFormat.read(text)
    }

    func saveOrder(_ order: HomeOrder) {
        try? prepare()
        try? Data(HomeOrderFormat.write(order).utf8).write(to: orderFile, options: .atomic)
    }

    func loadApps() -> [HomeAppInfo] {
        guard let data = try? Data(contentsOf: appsFile), data.count <= Self.maxAppsBytes,
              let apps = try? JSONDecoder().decode([HomeAppInfo].self, from: data) else { return [] }
        return apps
    }

    func saveApps(_ apps: [HomeAppInfo]) {
        try? prepare()
        if let data = try? JSONEncoder().encode(apps) {
            try? data.write(to: appsFile, options: .atomic)
        }
    }

    /// The shape of the icons, as `HomeCatalog.iconCorner`.
    func loadCorner() -> CGFloat? {
        guard let text = try? String(contentsOf: cornerFile, encoding: .utf8), let value = Double(text), (0...0.5).contains(value) else { return nil }
        return value
    }

    func saveCorner(_ corner: CGFloat) {
        try? prepare()
        try? Data("\(corner)".utf8).write(to: cornerFile, options: .atomic)
    }

    func loadIcon(for id: HomeAppId) -> CGImage? {
        guard let data = loadIconData(for: id) else { return nil }
        return PhonePicture.icon(data)
    }

    func loadIconData(for id: HomeAppId) -> Data? {
        let url = iconURL(for: id)
        guard let data = try? Data(contentsOf: url), data.count <= Self.maxIconBytes else { return nil }
        return data
    }

    func hasIcon(for id: HomeAppId) -> Bool {
        FileManager.default.fileExists(atPath: iconURL(for: id).path)
    }

    func saveIcon(_ png: Data, for id: HomeAppId) {
        guard !png.isEmpty, png.count <= Self.maxIconBytes else { return }
        try? prepare()
        try? png.write(to: iconURL(for: id), options: .atomic)
    }

    /// Removes cached icon files for apps that are no longer installed.
    func pruneIcons(keeping ids: Set<HomeAppId>) {
        let valid = Set(ids.map { iconFileName(for: $0) })
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: iconsFolder.path) else { return }
        for file in files where !valid.contains(file) {
            try? FileManager.default.removeItem(at: iconsFolder.appendingPathComponent(file))
        }
    }

    func forget() { try? FileManager.default.removeItem(at: folder) }

    private func prepare() throws {
        try FileManager.default.createDirectory(at: iconsFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func iconURL(for id: HomeAppId) -> URL {
        iconsFolder.appendingPathComponent(iconFileName(for: id))
    }

    private func iconFileName(for id: HomeAppId) -> String {
        let digest = SHA256.hash(data: Data(id.key.utf8))
        let hex = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return "\(hex).png"
    }
}
