import CoreGraphics
import CoreImage

/// The phone's wallpaper, blurred, for the connect screen. A blurred picture has no small parts, so few pixels
/// are enough.
struct Backdrop: @unchecked Sendable {
    let image: CGImage
    /// Letters on it have to be light.
    let isDark: Bool
    /// The same for the lower edge.
    let isDarkBelow: Bool
    /// White letters on clear glass, where Search is, cannot be read.
    let isBrightAtSearch: Bool
    /// The same where the clock is.
    let isBrightAtTop: Bool

    private static let width = 270.0
    private static let blur = 9.0

    /// Without a wallpaper (none saved yet, or a live one): colours of Mirror's own.
    init?(wallpaper: CGImage?) {
        guard let source = wallpaper ?? Self.ownColours() else { return nil }
        let scale = Self.width / Double(max(source.width, 1))
        let small = CIImage(cgImage: source).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: Self.blur).cropped(to: small.extent)
        let context = CIContext(options: [.cacheIntermediates: false])
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = context.createCGImage(blurred, from: blurred.extent.integral, format: .BGRA8, colorSpace: space) else { return nil }
        self.image = image
        isDark = Self.brightness(of: image, from: 1 / 3, to: 2 / 3) < 0.42
        isBrightAtSearch = Self.brightness(of: image, from: 0.8, to: 0.88) > 0.62
        isBrightAtTop = Self.brightness(of: image, from: 0.01, to: 0.07) > 0.62
        isDarkBelow = Self.brightness(of: image, from: 0.95, to: 1) < 0.42
    }

    /// Of a strip, from the top. The text is in the middle, so for that only the middle third counts.
    private static func brightness(of image: CGImage, from start: Double, to end: Double) -> Double {
        let height = Double(image.height)
        let strip = CGRect(x: 0, y: height * start, width: Double(image.width), height: max(1, height * (end - start)))
        var pixel: [UInt8] = [0, 0, 0, 0]
        guard let part = image.cropping(to: strip), let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return 1 }
        context.interpolationQuality = .medium
        context.draw(part, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (0.299 * Double(pixel[0]) + 0.587 * Double(pixel[1]) + 0.114 * Double(pixel[2])) / 255
    }

    private static func ownColours() -> CGImage? {
        let (width, height) = (270, 586)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        func colour(_ red: Double, _ green: Double, _ blue: Double) -> CGColor {
            CGColor(colorSpace: space, components: [red, green, blue, 1]) ?? .white
        }
        let base = [colour(0.98, 0.83, 0.66), colour(0.55, 0.78, 0.80), colour(0.27, 0.47, 0.70)]
        let light = [colour(0.93, 0.52, 0.46), colour(0.93, 0.52, 0.46).copy(alpha: 0) ?? .clear]
        guard let sky = CGGradient(colorsSpace: space, colors: base as CFArray, locations: [0, 0.55, 1]),
              let sun = CGGradient(colorsSpace: space, colors: light as CFArray, locations: [0, 1]) else { return nil }
        context.drawLinearGradient(sky, start: CGPoint(x: 0, y: height), end: CGPoint(x: width, y: 0), options: [])
        let middle = CGPoint(x: 40, y: 330)
        context.drawRadialGradient(sun, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 210, options: [])
        return context.makeImage()
    }
}
