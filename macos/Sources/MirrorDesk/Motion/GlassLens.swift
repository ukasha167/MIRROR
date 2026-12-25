import CoreGraphics
import Metal

/// Pictures of what one sees through a thick piece of clear glass with a round edge. The middle is flat and shows
/// the wallpaper as it is. The edge bends light (Snell's law), blue more than red, so it has fringes of colour.
/// A picture is made only when the glass or the wallpaper changes, so glass at rest costs nothing.
@MainActor
final class GlassLens {
    struct Piece: Equatable {
        /// Of the glass, in points. The origin is at the top left of the scene.
        var frame: CGRect
        /// Of the view that the wallpaper fills.
        var scene: CGSize
        var corner: CGFloat
        /// Pixels for each point.
        var scale: CGFloat
        /// The size of the phone on the screen: glass is thinner in a smaller window.
        var zoom: CGFloat
        /// How much darker than the picture the scene is, 0 to 1.
        var dim: CGFloat = 0
    }

    /// Nil without Metal. `GlassPanel` shows a blurred part of the wallpaper then.
    static let shared = GlassLens()

    /// As the shader reads them: four floats each.
    private struct Values {
        /// Origin and size of the glass, in pixels of the output.
        var frame: SIMD4<Float>
        /// Size of the scene in the same pixels, and the parts of the picture's width and height that are in view.
        var scene: SIMD4<Float>
        /// Corner, width of the round edge and thickness in pixels, then the dimming.
        var glass: SIMD4<Float>
        /// Pixels for each point at the size of a phone.
        var unit: SIMD4<Float>
    }

    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    /// The wallpaper and its blurred copy, for all panels.
    private var textures: [(image: CGImage, texture: MTLTexture)] = []

    private static let widest = 1200, largest = 4096

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.shader, options: nil), let function = library.makeFunction(name: "lens"),
              let pipeline = try? device.makeComputePipelineState(function: function) else { return nil }
        self.queue = queue
        self.pipeline = pipeline
    }

    func picture(of piece: Piece, before image: CGImage) -> CGImage? {
        let width = Int((piece.frame.width * piece.scale).rounded()), height = Int((piece.frame.height * piece.scale).rounded())
        guard width > 1, height > 1, width <= Self.largest, height <= Self.largest, piece.scene.width > 0, piece.scene.height > 0,
              let source = texture(of: image) else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderWrite]
        descriptor.storageMode = .shared
        guard let target = queue.device.makeTexture(descriptor: descriptor), let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeComputeCommandEncoder() else { return nil }
        // As `resizeAspectFill` cuts the wallpaper.
        let view = piece.scene.width / piece.scene.height, shape = CGFloat(source.width) / CGFloat(source.height)
        let scale = piece.scale, unit = piece.scale * piece.zoom
        let low = min(piece.frame.width, piece.frame.height) * scale / 2
        var values = Values(
            frame: SIMD4(Float(piece.frame.minX * scale), Float(piece.frame.minY * scale), Float(width), Float(height)),
            scene: SIMD4(Float(piece.scene.width * scale), Float(piece.scene.height * scale), Float(min(1, view / shape)), Float(min(1, shape / view))),
            glass: SIMD4(Float(min(piece.corner * scale, low)), Float(min(Self.edge * unit, low * 0.8)), Float(min(Self.thickness * unit, low * 1.1)), Float(piece.dim)),
            unit: SIMD4(Float(unit), 0, 0, 0))
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(source, index: 0)
        encoder.setTexture(target, index: 1)
        encoder.setBytes(&values, length: MemoryLayout<Values>.size, index: 0)
        let side = pipeline.threadExecutionWidth
        encoder.dispatchThreadgroups(MTLSize(width: (width + side - 1) / side, height: (height + 7) / 8, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: side, height: 8, depth: 1))
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed, let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data else { return nil }
        target.getBytes(data, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return context.makeImage()
    }

    /// In dp of a phone.
    private static let edge: CGFloat = 28, thickness: CGFloat = 46

    /// With its smaller copies: glass is never quite clear.
    private func texture(of image: CGImage) -> MTLTexture? {
        if let known = textures.first(where: { $0.image === image }) { return known.texture }
        let shrink = min(1, Double(Self.widest) / Double(max(image.width, 1)))
        let width = max(1, Int(Double(image.width) * shrink)), height = min(8192, max(1, Int(Double(image.height) * shrink)))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: true)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let texture = queue.device.makeTexture(descriptor: descriptor) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: width * 4)
        if texture.mipmapLevelCount > 1 {
            guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeBlitCommandEncoder() else { return nil }
            encoder.generateMipmaps(for: texture)
            encoder.endEncoding()
            buffer.commit()
        }
        textures = textures.suffix(1) + [(image, texture)]
        return texture
    }
}
