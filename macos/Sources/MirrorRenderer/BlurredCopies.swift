@preconcurrency import Accelerate
import CoreGraphics
import CoreVideo

/// Small copies of a picture, each half as wide and twice as blurred as the one before. Core Animation
/// draws them as large as the picture. They cost a few milliseconds once, and need no GPU context.
package enum BlurredCopies {
    package static let count = 4
    /// The first copy has a quarter of the picture's width.
    private static let firstStep = 4
    /// Pixels of a copy that the blur reaches over.
    private static let kernel: UInt32 = 7

    /// The least blurred one first. Empty for a picture in a format that the decoder does not make.
    static func of(_ picture: CVPixelBuffer) -> [CGImage] { quarter(of: picture).map(copies) ?? [] }

    /// The same for a drawing that is small already: a quarter of its size on screen.
    package static func of(small image: CGImage) -> [CGImage] {
        guard let pixels = Pixels(width: max(2, image.width), height: max(2, image.height)),
              let space = CGColorSpace(name: CGColorSpace.itur_709),
              let context = CGContext(
                  data: pixels.buffer.data, width: pixels.width, height: pixels.height, bitsPerComponent: 8,
                  bytesPerRow: pixels.buffer.rowBytes, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
        return copies(pixels)
    }

    private static func copies(_ first: Pixels) -> [CGImage] {
        var copy = first
        var images: [CGImage] = []
        for step in 0..<count {
            if step > 0 {
                guard let half = scaled(copy, width: max(2, copy.width / 2), height: max(2, copy.height / 2)) else { break }
                copy = half
            }
            guard let blurred = blurred(copy), let image = image(blurred) else { break }
            copy = blurred
            images.append(image)
        }
        return images
    }

    /// ARGB, 8 bits each.
    private final class Pixels {
        var buffer = vImage_Buffer()
        var width: Int { Int(buffer.width) }
        var height: Int { Int(buffer.height) }

        init?(width: Int, height: Int, bitsPerPixel: UInt32 = 32) {
            guard vImageBuffer_Init(&buffer, vImagePixelCount(height), vImagePixelCount(width), bitsPerPixel, 0) == kvImageNoError else { return nil }
        }

        deinit { free(buffer.data) }
    }

    private static func quarter(of picture: CVPixelBuffer) -> Pixels? {
        guard CVPixelBufferGetPixelFormatType(picture) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
              CVPixelBufferLockBaseAddress(picture, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        // Two of them share one colour value in each direction.
        let width = max(2, CVPixelBufferGetWidth(picture) / firstStep / 2 * 2), height = max(2, CVPixelBufferGetHeight(picture) / firstStep / 2 * 2)
        guard var light = plane(0, of: picture), var colour = plane(1, of: picture),
              let smallLight = Pixels(width: width, height: height, bitsPerPixel: 8),
              let smallColour = Pixels(width: width / 2, height: height / 2, bitsPerPixel: 16),
              let result = Pixels(width: width, height: height) else { return nil }
        var range = vImage_YpCbCrPixelRange(Yp_bias: 16, CbCr_bias: 128, YpRangeMax: 235, CbCrRangeMax: 240, YpMax: 255, YpMin: 0, CbCrMax: 255, CbCrMin: 0)
        var conversion = vImage_YpCbCrToARGB()
        guard vImageScale_Planar8(&light, &smallLight.buffer, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError,
              vImageScale_CbCr8(&colour, &smallColour.buffer, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError,
              vImageConvert_YpCbCrToARGB_GenerateConversion(
                  kvImage_YpCbCrToARGBMatrix_ITU_R_709_2, &range, &conversion, kvImage420Yp8_CbCr8, kvImageARGB8888,
                  vImage_Flags(kvImageNoFlags)) == kvImageNoError,
              vImageConvert_420Yp8_CbCr8ToARGB8888(
                  &smallLight.buffer, &smallColour.buffer, &result.buffer, &conversion, nil, 255, vImage_Flags(kvImageNoFlags)) == kvImageNoError
        else { return nil }
        return result
    }

    private static func plane(_ index: Int, of picture: CVPixelBuffer) -> vImage_Buffer? {
        guard let data = CVPixelBufferGetBaseAddressOfPlane(picture, index) else { return nil }
        return vImage_Buffer(
            data: data, height: vImagePixelCount(CVPixelBufferGetHeightOfPlane(picture, index)),
            width: vImagePixelCount(CVPixelBufferGetWidthOfPlane(picture, index)), rowBytes: CVPixelBufferGetBytesPerRowOfPlane(picture, index))
    }

    private static func scaled(_ source: Pixels, width: Int, height: Int) -> Pixels? {
        guard let result = Pixels(width: width, height: height),
              vImageScale_ARGB8888(&source.buffer, &result.buffer, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return nil }
        return result
    }

    private static func blurred(_ source: Pixels) -> Pixels? {
        guard let result = Pixels(width: source.width, height: source.height),
              vImageTentConvolve_ARGB8888(
                  &source.buffer, &result.buffer, nil, 0, 0, kernel, kernel, nil, vImage_Flags(kvImageEdgeExtend)) == kvImageNoError
        else { return nil }
        return result
    }

    private static func image(_ pixels: Pixels) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.itur_709),
              let context = CGContext(
                  data: pixels.buffer.data, width: pixels.width, height: pixels.height, bitsPerComponent: 8,
                  bytesPerRow: pixels.buffer.rowBytes, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) else { return nil }
        // Copies the pixels.
        return context.makeImage()
    }
}
