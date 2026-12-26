import Foundation
import MirrorLink
import UniformTypeIdentifiers

/// Something of the Mac that an app on the phone may ask for.
struct ShareOffer: Sendable {
    enum Source: Sendable {
        case file(URL)
        /// Made only when the phone wants it, for example a PNG from a copied picture.
        case made(@Sendable () throws -> Data)
    }

    let id: UUID
    /// As the phone shows it.
    let name: String
    let mime: String
    /// Nil when nobody knows it yet.
    let size: UInt64?
    let source: Source

    /// Nil for a folder and for a file that cannot be read: no app takes those.
    init?(file: URL) {
        guard let values = try? file.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize else { return nil }
        id = UUID()
        name = PhoneFileName.clean(file.lastPathComponent)
        mime = Self.mime(of: file)
        self.size = UInt64(size)
        source = .file(file)
    }

    init(name: String, type: UTType, make: @escaping @Sendable () throws -> Data) {
        id = UUID()
        self.name = name
        mime = type.preferredMIMEType ?? Self.anyType
        size = nil
        source = .made(make)
    }

    static let anyType = "application/octet-stream"

    static func mime(of file: URL) -> String {
        UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? anyType
    }

    var message: ShareFile { ShareFile(file: id, name: name, mime: mime, size: size ?? .max) }

    /// The file to send, and whether to delete it afterwards.
    func file(in folder: URL) throws -> URL {
        switch source {
        case .file(let url): return url
        case .made(let make):
            let place = folder.appendingPathComponent(name)
            try make().write(to: place)
            return place
        }
    }
}
