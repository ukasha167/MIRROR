import AppKit
import MirrorLink
import UniformTypeIdentifiers

/// Keeps the clipboards of the Mac and the phone in step over the link: text, rich text, links, pictures and files.
/// Pictures and files go by name, and move only when somebody pastes them.
///
/// macOS tells nobody about a copy. So this reads one number once a second, and only while a phone is connected.
@MainActor
final class ShareClipboard {
    /// The phone's helper takes no longer text.
    static let longest = 400_000
    private static let pause = 1.0

    private let center: ShareCenter
    private let pasteboard: NSPasteboard
    private var state = ClipboardSyncState()
    private var lastCount: Int
    /// The copy that both sides have.
    private var sharedCount: Int?
    private var timer: Timer?
    /// The pasteboard keeps its items, not who fills them.
    private var promises: [PastePromise] = []
    /// A copy is on both sides now.
    var onCopied: (CopyChip.Kind) -> Void = { _ in }
    /// Tests replace it.
    var mayRead: () -> Bool

    init(_ center: ShareCenter, pasteboard: NSPasteboard = .general) {
        (self.center, self.pasteboard) = (center, pasteboard)
        lastCount = pasteboard.changeCount
        mayRead = { Self.mayRead(pasteboard) }
    }

    /// The user may have told macOS to ask before an app reads the clipboard. Then a question may come only while
    /// Mirror is in front, where it makes sense.
    private static func mayRead(_ pasteboard: NSPasteboard) -> Bool {
        guard #available(macOS 15.4, *) else { return true }
        return switch pasteboard.accessBehavior {
        case .alwaysDeny: false
        case .ask: NSApp?.isActive == true
        default: true
        }
    }

    var isOn: Bool { timer != nil }

    /// What the Mac holds now stays on the Mac: the user copied it before there was a phone.
    func start() {
        guard timer == nil else { return }
        lastCount = pasteboard.changeCount
        let timer = Timer(timeInterval: Self.pause, repeats: true) { [weak self] _ in MainActor.assumeIsolated { _ = self?.sync() } }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - To the phone

    /// True when something new went to the phone. `isPaste`: the user wants it there now, also what is older than the
    /// connection.
    @discardableResult
    func sync(isPaste: Bool = false) -> Bool {
        let count = pasteboard.changeCount
        guard isPaste ? count != sharedCount : count != lastCount, isOn, center.isReady, mayRead() else { return false }
        (lastCount, sharedCount) = (count, count)
        // Password managers mark what they copy.
        guard !PasteboardMarkers.shouldSkip(types: pasteboard.types?.map(\.rawValue) ?? []) else { return false }
        let files = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
            .prefix(100).compactMap(ShareOffer.init(file:))
        if !files.isEmpty { return send(files, files.count == 1 ? .file : .files(files.count)) }
        let text = pasteboard.string(forType: .string) ?? pasteboard.string(forType: .URL) ?? ""
        if text.isEmpty { return picture(count).map { send([$0], .picture) } ?? false }
        guard text.utf8.count <= Self.longest, state.macChanged(to: text) != nil else { return false }
        center.send([SetClipboard(text: Data(text.utf8), html: Data(html().utf8), files: 0)])
        onCopied(Self.isLink(text) ? .link : .text)
        return true
    }

    private func send(_ offers: [ShareOffer], _ kind: CopyChip.Kind) -> Bool {
        center.send(center.offer(offers) + [SetClipboard(text: Data(), html: Data(), files: UInt8(offers.count))])
        onCopied(kind)
        return true
    }

    /// A picture without a file, such as a part of the screen. Its bytes are read when the phone wants them.
    private func picture(_ count: Int) -> ShareOffer? {
        guard let type = pasteboard.availableType(from: [.png, .tiff]) else { return nil }
        let source = Source(pasteboard: pasteboard)
        return ShareOffer(name: "Picture.png", type: .png) {
            guard source.pasteboard.changeCount == count, let data = source.pasteboard.data(forType: type) else {
                throw CocoaError(.fileNoSuchFile)
            }
            guard type != .png else { return data }
            guard let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return png
        }
    }

    /// AppKit lets any thread read a pasteboard.
    private struct Source: @unchecked Sendable { let pasteboard: NSPasteboard }

    private func html() -> String {
        var html = pasteboard.string(forType: .html) ?? ""
        if html.isEmpty, let rtf = pasteboard.data(forType: .rtf), rtf.count <= Self.longest,
           let rich = NSAttributedString(rtf: rtf, documentAttributes: nil),
           let data = try? rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.html]) {
            html = String(decoding: data, as: UTF8.self)
        }
        return html.utf8.count <= Self.longest ? html : ""
    }

    // MARK: - From the phone

    func received(_ items: ShareCenter.Items) {
        guard isOn else { return }
        if !items.files.isEmpty {
            promises = items.files.map { PastePromise($0, center) }
            write(promises.map(\.item))
            onCopied(items.files.count > 1 ? .files(items.files.count) : FilePromise.type(of: items.files[0]).conforms(to: .image) ? .picture : .file)
        } else if state.phoneChanged(to: items.text) {
            let item = NSPasteboardItem()
            item.setString(items.text, forType: .string)
            if !items.html.isEmpty { item.setString(items.html, forType: .html) }
            // Only a link and nothing else. An app that takes links gets it as one.
            if Self.isLink(items.text) { item.setString(items.text, forType: .URL) }
            promises = []
            write([item])
            onCopied(Self.isLink(items.text) ? .link : .text)
        }
    }

    private static func isLink(_ text: String) -> Bool {
        !text.contains(where: \.isWhitespace) && URL(string: text).map { ["http", "https"].contains($0.scheme) } == true
    }

    private func write(_ items: [NSPasteboardItem]) {
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
        lastCount = pasteboard.changeCount
        sharedCount = lastCount
    }
}
