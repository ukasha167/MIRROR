import AppKit

/// Icons cut to the phone's shape, in the size in which they show. So the window server neither cuts nor scales them
/// while a page moves.
@MainActor
final class HomeIconArt {
    private struct Key: Hashable {
        let app: HomeAppId
        let pixels: Int
    }

    private let catalog: HomeCatalog
    private var cut: [Key: CGImage] = [:]

    init(_ catalog: HomeCatalog) { self.catalog = catalog }

    var corner: CGFloat { catalog.iconCorner }

    /// Nil until the phone has sent the icon.
    func icon(_ app: HomeAppId, side: CGFloat, scale: CGFloat) -> CGImage? {
        let key = Key(app: app, pixels: Int((side * scale).rounded()))
        if let known = cut[key] { return known }
        guard let icon = catalog.icon(for: app), let image = Self.cut(icon, pixels: key.pixels, corner: corner) else { return nil }
        cut[key] = image
        return image
    }

    /// Nil: all of them, as after another icon shape.
    func forget(_ app: HomeAppId? = nil) {
        if let app { cut = cut.filter { $0.key.app != app } } else { cut = [:] }
    }

    static func cut(_ icon: CGImage, pixels: Int, corner: CGFloat) -> CGImage? {
        guard pixels > 0, let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let whole = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        let radius = min(corner, 0.5) * whole.width
        context.addPath(CGPath(roundedRect: whole, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.clip()
        context.interpolationQuality = .high
        context.draw(icon, in: whole)
        return context.makeImage()
    }

    /// The phone's ARGB. Nil when it does not know the colour.
    static func colour(_ argb: UInt32) -> CGColor? {
        guard argb >> 24 > 0 else { return nil }
        func part(_ shift: UInt32) -> CGFloat { CGFloat(argb >> shift & 0xFF) / 255 }
        return CGColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: 1)
    }
}
