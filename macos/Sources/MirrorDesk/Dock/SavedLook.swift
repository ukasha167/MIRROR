import CoreGraphics
import Foundation
import ImageIO
import MirrorLink

/// What the window needs to know before the phone answers.
struct SavedPhone: Codable, Equatable, Sendable {
    var name: String?
    /// What the user calls it on this Mac.
    var ownName: String?
    /// The size of its screen, in dp.
    var screen: CGSize?
    /// Pixels for each 160 dp.
    var dpi: Double?
    var look = PhoneLook()
    /// Android's number of the wallpaper. Nil when it came over the cable, which does not tell it.
    var wallpaperNumber: UInt32?

    /// What the user reads.
    var title: String? { ownName ?? name }
}

/// Keeps what the phone looks like between launches, so that the window has the phone's shape and wallpaper
/// before the phone answers. The pairing itself is in the keychain.
struct SavedLook: Sendable {
    let folder: URL

    private var file: URL { folder.appendingPathComponent("look.json") }
    private var wallpaper: URL { folder.appendingPathComponent("wallpaper.jpg") }

    static let standard = SavedLook(folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Mirror/Phone", isDirectory: true))

    /// Nil when none is saved, or when it cannot be read: the next cable brings a new one.
    func load() -> SavedPhone? {
        guard let data = try? Data(contentsOf: file), var phone = try? JSONDecoder().decode(SavedPhone.self, from: data) else { return nil }
        phone.look.wallpaper = try? Data(contentsOf: wallpaper)
        return phone
    }

    func save(_ phone: SavedPhone) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var fields = phone
        fields.look.wallpaper = nil
        try JSONEncoder().encode(fields).write(to: file, options: .atomic)
        if let picture = phone.look.wallpaper {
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
