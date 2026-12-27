import AppKit
import MirrorLink
import UniformTypeIdentifiers

/// A file that was copied on the phone. The app that pastes it waits until it is here. The next paste finds it.
@MainActor
final class PastePromise: NSObject, NSPasteboardItemDataProvider {
    /// Then the user sees that something goes on.
    private static let quiet = 0.3

    private let file: PhoneFile
    private let center: ShareCenter
    private let folder = PastePromise.folder.appendingPathComponent(UUID().uuidString)
    private var place: URL?
    private var isFetching = false

    init(_ file: PhoneFile, _ center: ShareCenter) { (self.file, self.center) = (file, center) }

    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mirror-pasted")

    var item: NSPasteboardItem {
        let item = NSPasteboardItem()
        let type = FilePromise.type(of: file)
        var types: [NSPasteboard.PasteboardType] = [.fileURL]
        if type.conforms(to: .image) { types.append(.init(type.identifier)) }
        item.setDataProvider(self, forTypes: types)
        return item
    }

    private struct Item: @unchecked Sendable { let item: NSPasteboardItem }

    /// AppKit asks on the main thread.
    nonisolated func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        guard Thread.isMainThread else { return }
        let item = Item(item: item)
        MainActor.assumeIsolated { fill(item.item, type) }
    }

    private func fill(_ item: NSPasteboardItem, _ type: NSPasteboard.PasteboardType) {
        guard let place = fetch() else { return }
        if type == .fileURL {
            item.setString(place.absoluteString, forType: type)
        } else if let data = try? Data(contentsOf: place, options: .alwaysMapped) {
            item.setData(data, forType: type)
        }
    }

    /// Keeps the app's windows alive meanwhile.
    private func fetch() -> URL? {
        if let place, FileManager.default.fileExists(atPath: place.path) { return place }
        guard !isFetching, (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        isFetching = true
        defer { isFetching = false }
        let wait = center.fetchNow(file, to: folder.appendingPathComponent(file.name))
        let panel = PastePanel(file.name, from: center.phoneName()) { wait.cancel() }
        let start = Date()
        while !wait.isDone {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
            panel.handleClicks(until: .distantPast)
            if Date().timeIntervalSince(start) > Self.quiet { panel.show(wait.fraction) }
        }
        panel.close()
        place = wait.place
        return place
    }
}

/// How far a file is that somebody waits for. Any thread may write.
final class FetchWait: @unchecked Sendable {
    private let lock = NSLock()
    private var state = (isDone: false, place: URL?.none, fraction: 0.0)
    private var task: Task<Void, Never>?

    var isDone: Bool { lock.withLock { state.isDone } }
    var place: URL? { lock.withLock { state.place } }
    var fraction: Double { lock.withLock { state.fraction } }
    func show(_ progress: FileTransfer.Progress) {
        lock.withLock { state.fraction = progress.total > 0 ? Double(progress.sent) / Double(progress.total) : 0 }
    }
    /// A cancelled wait stays without a file, also when the last bytes come at the same moment.
    func end(_ place: URL?) { lock.withLock { if !state.isDone { (state.isDone, state.place) = (true, place) } } }
    func follow(_ task: Task<Void, Never>) { lock.withLock { self.task = task } }
    /// The user wants it no more.
    func cancel() {
        end(nil)
        lock.withLock { task }?.cancel()
    }
}
