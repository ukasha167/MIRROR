import Foundation

/// What one dropped file or folder holds, with the names it gets on the phone.
package struct FileManifest: Equatable, Sendable {
    struct File: Equatable, Sendable {
        let source: URL
        /// On the phone, from the item's own name on: "Trip/day 1/a.jpg".
        let path: String
        var size: UInt64
        var modifiedMs: UInt64
    }

    private(set) var files: [File] = []
    /// The others come with their files.
    private(set) var emptyFolders: [String] = []
    /// What cannot go to the phone, by its path on the phone.
    private(set) var skipped: [FileTransfer.Missing] = []

    var bytes: UInt64 { files.reduce(0) { $0 + $1.size } }

    /// Reads the folder tree. The same tree always gives the same names, so that a later try goes on where the
    /// last one stopped. A link that was dropped itself is followed. Links inside a folder are not: they may lead
    /// back into it.
    init(of item: URL) throws {
        let source = item.resolvingSymlinksInPath()
        let name = PhoneFileName.clean(item.lastPathComponent)
        guard let about = About(source) else { throw FileTransferFailure.cannotRead(item.lastPathComponent) }
        switch about.kind {
        case .file: files = [File(source: source, path: name, size: about.size, modifiedMs: about.modifiedMs)]
        case .folder: try readFolders(from: source, name)
        case .other: throw FileTransferFailure.cannotRead(item.lastPathComponent)
        }
    }

    private mutating func readFolders(from source: URL, _ name: String) throws {
        var folders = [(source, name)]
        while let (folder, path) = folders.popLast() {
            try Task.checkCancellation()
            guard let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: About.keys) else {
                skipped.append(.init(path: path, reason: words("This Mac could not read the folder. Check that you may open it.")))
                continue
            }
            var taken: Set<String> = []
            var isEmpty = true
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                // Finder's notes about its own windows.
                if entry.lastPathComponent == ".DS_Store" { continue }
                let about = About(entry)
                let name = "\(path)/\(Self.free(entry.lastPathComponent, isFolder: about?.kind == .folder, &taken))"
                switch about?.kind {
                case .file?:
                    files.append(File(source: entry, path: name, size: about?.size ?? 0, modifiedMs: about?.modifiedMs ?? 0))
                    isEmpty = false
                case .folder?:
                    folders.append((entry, name))
                    isEmpty = false
                case .other?: skipped.append(.init(path: name, reason: words("It is a link or a device, not a file. Send the file itself.")))
                case nil: skipped.append(.init(path: name, reason: words("This Mac could not read it. Check that you may open it.")))
                }
            }
            if isEmpty { emptyFolders.append(path) }
        }
    }

    /// The phone takes "a.txt" and "A.TXT" for the same file. So may two names be after `clean`.
    private static func free(_ original: String, isFolder: Bool, _ taken: inout Set<String>) -> String {
        let clean = PhoneFileName.clean(original)
        var name = clean
        var number = 1
        while !taken.insert(name.folding(options: .caseInsensitive, locale: nil)).inserted {
            name = PhoneFileName.numbered(clean, number, isFolder: isFolder)
            number += 1
        }
        return name
    }

    package static func isFolder(_ item: URL) -> Bool { About(item.resolvingSymlinksInPath())?.kind == .folder }

    /// The file changed while it was on its way.
    mutating func update(_ index: Int, _ about: About) {
        files[index].size = about.size
        files[index].modifiedMs = about.modifiedMs
    }

    /// What the Mac's file system says about one entry.
    struct About: Equatable, Sendable {
        enum Kind { case file, folder, other }
        static let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .fileSizeKey, .contentModificationDateKey]

        let kind: Kind
        let size: UInt64
        let modifiedMs: UInt64

        init?(_ url: URL) {
            // A URL remembers its answers.
            var url = url
            url.removeAllCachedResourceValues()
            guard let values = try? url.resourceValues(forKeys: Set(Self.keys)) else { return nil }
            kind = values.isRegularFile == true ? .file : values.isDirectory == true ? .folder : .other
            size = UInt64(clamping: values.fileSize ?? 0)
            let seconds = values.contentModificationDate?.timeIntervalSince1970 ?? 0
            modifiedMs = UInt64(max(0, min(seconds, 4_102_444_800)) * 1000)
        }
    }
}
