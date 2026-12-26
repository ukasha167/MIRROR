import Foundation
import UniformTypeIdentifiers

/// Drags, copies and files between the Mac and the phone's apps. They go over the connection without a session, so they
/// work without a window.
public enum ShareEvent: Equatable, Sendable {
    /// A new connection, whose phone can share. Tell it again whether to watch the clipboard.
    case connected
    case message(LinkMessage)
}

extension PhoneLink {
    /// Sends messages that belong together, in one piece. Throws `notSupported` when the helper is too old.
    public func share(_ messages: [any LinkPayload]) throws(LinkFailure) {
        guard let idle else { throw .notConnected }
        for message in messages { try idle.send(message) }
    }

    /// What comes on the connection without a session.
    func heard(_ message: LinkMessage) async {
        if case .phoneScreen(let screen) = message { await heard(screen) } else { shareFeed.yield(.message(message)) }
    }
}

/// A file that the phone offers. It moves only when `PhoneFetch` asks for it.
public struct PhoneFile: Equatable, Hashable, Sendable {
    public let id: UUID
    /// Safe as a name on the Mac, and never empty.
    public let name: String
    public let mime: String
    /// Nil when the phone's app does not know it.
    public let size: UInt64?

    public init(id: UUID, name: String, mime: String, size: UInt64) {
        self.id = id
        self.name = Self.clean(name, mime)
        self.mime = mime
        // The phone writes -1.
        self.size = size > UInt64(Int64.max) ? nil : size
    }

    public init(_ item: PhoneItem) { self.init(id: item.file, name: item.name, mime: item.mime, size: item.size) }
    public init(_ recent: RecentFile) { self.init(id: recent.file, name: recent.name, mime: recent.mime, size: recent.size) }

    /// The phone's words are not to be trusted: only the last part counts, without what Finder cannot show.
    static func clean(_ name: String, _ mime: String) -> String {
        let last = name.split(whereSeparator: { $0 == "/" || $0 == "\0" }).last.map(String.init) ?? ""
        var clean = String(String.UnicodeScalarView(last.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
            .replacingOccurrences(of: ":", with: "-")
        while clean.hasPrefix(".") { clean.removeFirst() }
        while clean.utf8.count > 240 { clean.removeLast() }
        if clean.trimmingCharacters(in: .whitespaces).isEmpty { clean = "From the phone" }
        if (clean as NSString).pathExtension.isEmpty, let ending = UTType(mimeType: mime)?.preferredFilenameExtension {
            clean += ".\(ending)"
        }
        return clean
    }
}
