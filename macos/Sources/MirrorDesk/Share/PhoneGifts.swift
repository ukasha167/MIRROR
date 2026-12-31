import AppKit
import MirrorLink
import SystemConfiguration
import UserNotifications

/// What the user sends from Mirror's app or the share sheet of the phone. Files go to Downloads, a text to the clipboard,
/// and a notification says so. A click on it shows the file or opens the link.
@MainActor
final class PhoneGifts {
    /// What a click on the notification does. The user has read the address in it by then.
    enum Click: Equatable {
        case show(URL)
        case open(URL)
        case nothing
    }

    struct Notice: Equatable {
        var title: String
        var text: String
        var click = Click.nothing
    }

    private let center: ShareCenter
    private let folder: URL
    private let pasteboard: NSPasteboard
    /// Tests replace it.
    var tell: @MainActor (Notice) -> Void = GiftNotice.post

    init(_ center: ShareCenter, folder: URL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0],
         pasteboard: NSPasteboard = .general) {
        (self.center, self.folder, self.pasteboard) = (center, folder, pasteboard)
    }

    /// The Mac's name from System Settings. `Host.current()` may ask the network for it, and wait.
    static var macName: String { (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac" }

    private var phone: String { center.phoneName() ?? words("the phone") }

    func received(_ items: ShareCenter.Items) async {
        if !items.text.isEmpty { copy(items.text, isAlone: items.files.isEmpty) }
        guard !items.files.isEmpty else { return }
        var saved: [URL] = []
        var failure: (any Error)?
        for file in items.files {
            do { saved.append(try await center.fetch(file, to: FreeName.url(file.name, in: folder))) } catch { failure = error }
        }
        if let first = saved.first {
            let title = saved.count == 1 ? first.lastPathComponent : words("\(saved.count) files")
            tell(Notice(title: title, text: words("From \(phone), in Downloads"), click: .show(first)))
        }
        if let failure { tell(Notice(title: words("A file from \(phone) did not arrive"), text: Advice(failure).text)) }
    }

    private func copy(_ text: String, isAlone: Bool) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let link = Self.link(text)
        // With files it is their description, and one notification is enough.
        guard isAlone else { return }
        tell(Notice(title: link == nil ? words("Copied from \(phone)") : words("Link from \(phone)"),
                    text: String(text.prefix(300)), click: link.map(Click.open) ?? .nothing))
    }

    /// Only an address and nothing else, and only one that a browser opens.
    nonisolated static func link(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text), url.host() != nil,
              ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }
}

/// The notification of one gift. `SystemNotificationDelivery` is the app's delegate and passes the clicks on.
enum GiftNotice {
    private static let showField = "mirror.gift.show"
    private static let openField = "mirror.gift.open"

    @MainActor static func post(_ notice: PhoneGifts.Notice) {
        // Throws an Objective-C exception in a program without a bundle.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let content = UNMutableNotificationContent()
        (content.title, content.body, content.sound) = (notice.title, notice.text, .default)
        switch notice.click {
        case .show(let file): content.userInfo = [showField: file.path]
        case .open(let link): content.userInfo = [openField: link.absoluteString]
        case .nothing: break
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "mirror.gift.\(UUID().uuidString)", content: content, trigger: nil))
    }

    /// `.nothing` also when the notification is another one.
    static func click(on info: [AnyHashable: Any]) -> PhoneGifts.Click {
        if let path = info[showField] as? String { return .show(URL(fileURLWithPath: path)) }
        if let link = (info[openField] as? String).flatMap(PhoneGifts.link) { return .open(link) }
        return .nothing
    }

    @MainActor static func follow(_ click: PhoneGifts.Click) {
        switch click {
        case .show(let file): NSWorkspace.shared.activateFileViewerSelecting([file])
        case .open(let link): NSWorkspace.shared.open(link)
        case .nothing: break
        }
    }
}
