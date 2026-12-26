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
        let panel = PastePanel(file.name)
        let start = Date()
        while !wait.isDone {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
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

    var isDone: Bool { lock.withLock { state.isDone } }
    var place: URL? { lock.withLock { state.place } }
    var fraction: Double { lock.withLock { state.fraction } }
    func show(_ progress: FileTransfer.Progress) {
        lock.withLock { state.fraction = progress.total > 0 ? Double(progress.sent) / Double(progress.total) : 0 }
    }
    func end(_ place: URL?) { lock.withLock { (state.isDone, state.place) = (true, place) } }
}

/// "Pasting photo.jpg" beside the pointer.
@MainActor
private final class PastePanel {
    private let name: String
    private var panel: NSPanel?
    private let bar = NSProgressIndicator()

    init(_ name: String) { self.name = name }

    func show(_ fraction: Double) {
        if panel == nil { open() }
        bar.doubleValue = fraction
    }

    func close() { panel?.close() }

    private func open() {
        let size = CGSize(width: 240, height: 58)
        let mouse = NSEvent.mouseLocation
        let panel = NSPanel(contentRect: CGRect(x: mouse.x + 16, y: mouse.y - size.height - 16, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        let back = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        (back.material, back.state, back.wantsLayer) = (.hudWindow, .active, true)
        back.layer?.cornerRadius = 14
        back.layer?.masksToBounds = true
        let label = NSTextField(labelWithString: "Pasting \(name)")
        label.lineBreakMode = .byTruncatingMiddle
        label.frame = CGRect(x: 14, y: 30, width: size.width - 28, height: 18)
        bar.isIndeterminate = false
        bar.maxValue = 1
        bar.frame = CGRect(x: 14, y: 10, width: size.width - 28, height: 14)
        back.addSubview(label)
        back.addSubview(bar)
        panel.contentView = back
        panel.orderFrontRegardless()
        self.panel = panel
    }
}
