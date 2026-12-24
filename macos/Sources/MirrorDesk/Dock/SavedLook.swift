import CoreGraphics
import Foundation
import ImageIO
import MirrorLink

/// Keeps what the phone looks like between launches, so that the window has the phone's shape and wallpaper
/// before the phone answers. The pairing itself is in the keychain.
struct SavedLook: Sendable {
    let folder: URL

    private var file: URL { folder.appendingPathComponent("look.json") }
    private var wallpaper: URL { folder.appendingPathComponent("wallpaper.jpg") }

    static let standard = SavedLook(folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Mirror/Phone", isDirectory: true))

    /// Nil when none is saved, or when it cannot be read: the next cable brings a new one.
    func load() -> PhoneLook? {
        guard let data = try? Data(contentsOf: file), var look = try? JSONDecoder().decode(PhoneLook.self, from: data) else { return nil }
        look.wallpaper = try? Data(contentsOf: wallpaper)
        return look
    }

    func save(_ look: PhoneLook) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var fields = look
        fields.wallpaper = nil
        try JSONEncoder().encode(fields).write(to: file, options: .atomic)
        if let picture = look.wallpaper {
            try picture.write(to: wallpaper, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: wallpaper)
        }
    }

    func forget() { try? FileManager.default.removeItem(at: folder) }
}

extension PhoneLook {
    private static let longestSide = 1200

    /// The wallpaper, at most 1200 pixels high. The data came from the phone, so ImageIO makes a small copy
    /// and never the whole picture that a crafted file could claim to be.
    func picture() -> CGImage? {
        guard let wallpaper, let source = CGImageSourceCreateWithData(wallpaper as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.jpeg" else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: Self.longestSide,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}
