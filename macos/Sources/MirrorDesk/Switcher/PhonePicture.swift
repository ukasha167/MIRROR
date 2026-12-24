import CoreGraphics
import Foundation
import ImageIO
import MirrorLink
import UniformTypeIdentifiers

/// Pictures that came from the phone. Their size is read and checked before anything is decoded, so a
/// small file cannot ask for much memory.
enum PhonePicture {
    static let longestSide = 1024
    static let longestIconSide = 256

    /// Nil for an empty picture, one that is not a JPEG, and one whose size is not the one it came with.
    static func jpeg(_ message: TaskPicture) -> CGImage? {
        decode(message.jpeg, .jpeg, longest: longestSide) { $0 == Int(message.width) && $1 == Int(message.height) }
    }

    static func icon(_ data: Data) -> CGImage? {
        decode(data, .png, longest: longestIconSide) { _, _ in true }
    }

    private static func decode(_ data: Data, _ type: UTType, longest: Int, fits: (Int, Int) -> Bool) -> CGImage? {
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceTypeIdentifierHint: type.identifier] as CFDictionary),
              CGImageSourceGetType(source) as String? == type.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...longest).contains(width), (1...longest).contains(height), fits(width, height) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
