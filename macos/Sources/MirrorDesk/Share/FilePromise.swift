import AppKit
import MirrorLink
import UniformTypeIdentifiers

/// A file of the phone in a drag on the Mac. It comes from the phone when something takes the drop.
final class FilePromise: NSObject, NSFilePromiseProviderDelegate, @unchecked Sendable {
    let file: PhoneFile
    private let center: ShareCenter
    private static let queue = OperationQueue()

    init(_ file: PhoneFile, _ center: ShareCenter) { (self.file, self.center) = (file, center) }

    static func type(of file: PhoneFile) -> UTType {
        UTType(mimeType: file.mime) ?? UTType(filenameExtension: (file.name as NSString).pathExtension) ?? .data
    }

    @MainActor var provider: NSFilePromiseProvider {
        let provider = NSFilePromiseProvider(fileType: Self.type(of: file).identifier, delegate: self)
        // The provider keeps its delegate only weakly.
        provider.userInfo = self
        return provider
    }

    func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { file.name }

    func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler done: @escaping ((any Error)?) -> Void) {
        let done = Done(call: done)
        Task { @MainActor [center, file] in
            do {
                try await center.fetch(file, to: url)
                done.call(nil)
            } catch {
                done.call(Advice(error).error)
            }
        }
    }

    func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { Self.queue }

    private struct Done: @unchecked Sendable { let call: ((any Error)?) -> Void }

    /// What to put in a drag, each with its picture.
    @MainActor static func writers(
        for items: ShareCenter.Items, _ center: ShareCenter, keep: (FilePromise) -> Void
    ) -> [(any NSPasteboardWriting, NSImage)] {
        if items.files.isEmpty {
            guard !items.text.isEmpty else { return [] }
            return [(items.text as NSString, NSWorkspace.shared.icon(for: .plainText))]
        }
        return items.files.map { file in
            let promise = FilePromise(file, center)
            keep(promise)
            return (promise.provider, NSWorkspace.shared.icon(for: type(of: file)))
        }
    }
}
