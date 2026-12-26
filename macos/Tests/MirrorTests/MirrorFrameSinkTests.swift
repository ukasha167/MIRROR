import AppKit
import CoreVideo
import Metal
import QuartzCore
import Testing
@testable import MirrorRenderer

/// What the picture layer shows. No window goes on screen.
@MainActor
struct MirrorFrameSinkTests {
    /// Red above blue, in BT.709 video range. `moved`: blue above red.
    static func picture(width: Int = 64, height: Int = 64, moved: Bool = false) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &made)
        let buffer = try #require(made)
        CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        for (plane, top, bottom) in [(0, [63, 63], [32, 32]), (1, [102, 240], [240, 118])] as [(Int, [UInt8], [UInt8])] {
            let base = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, plane))
            let (rows, stride) = (CVPixelBufferGetHeightOfPlane(buffer, plane), CVPixelBufferGetBytesPerRowOfPlane(buffer, plane))
            for row in 0..<rows {
                for x in 0..<64 { base.storeBytes(of: ((row < rows / 2) != moved ? top : bottom)[x % 2], toByteOffset: row * stride + x, as: UInt8.self) }
            }
        }
        return buffer
    }

    /// What a new display shows until its first app has drawn.
    static func empty() throws -> CVPixelBuffer {
        let buffer = try picture()
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        for (plane, value) in [(0, Int32(16)), (1, 128)] {
            memset(try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, plane)), value,
                   CVPixelBufferGetBytesPerRowOfPlane(buffer, plane) * CVPixelBufferGetHeightOfPlane(buffer, plane))
        }
        return buffer
    }

    private func picture(width: Int = 64) throws -> CVPixelBuffer { try Self.picture(width: width) }

    private func shows(_ layer: CALayer?, _ picture: CVPixelBuffer) -> Bool {
        guard let contents = layer?.contents, let surface = CVPixelBufferGetIOSurface(picture)?.takeUnretainedValue() else { return false }
        return (contents as AnyObject) === surface
    }

    @Test("A covered window keeps its picture, and shows the newest one when it is visible again")
    func covered() throws {
        let view = MirrorSurfaceView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let pictures = try (0..<4).map { _ in try picture() }
        view.frames.submit(pixelBuffer: pictures[0])
        #expect(shows(view.layer, pictures[0]))
        view.frames.setVisible(false)
        view.frames.submit(pixelBuffer: pictures[1])
        view.frames.submit(pixelBuffer: pictures[2])
        #expect(shows(view.layer, pictures[0]))
        view.frames.setVisible(true)
        #expect(shows(view.layer, pictures[2]))
        view.frames.close()
        view.frames.submit(pixelBuffer: pictures[3])
        #expect(shows(view.layer, pictures[2]))
    }

    /// Core Animation drops the animations of a layer that is not on screen, so this one counts them.
    private final class CountingLayer: CALayer {
        nonisolated(unsafe) var fades = 0
        override func add(_ animation: CAAnimation, forKey key: String?) {
            if animation is CATransition { fades += 1 }
            super.add(animation, forKey: key)
        }
    }

    @Test("The first picture of another size fades in, and no other one")
    func fade() throws {
        let layer = CountingLayer()
        let frames = MirrorFrameSink(layer: layer)
        for (width, fades) in [(64, 0), (64, 0), (128, 1), (128, 1), (64, 2)] {
            let picture = try picture(width: width)
            frames.submit(pixelBuffer: picture)
            #expect(layer.fades == fades && shows(layer, picture))
        }
    }

    @Test("The window's occlusion notice reaches the frames")
    func notice() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let view = MirrorSurfaceView(frame: .zero)
        window.contentView = view
        let (first, second) = (try picture(), try picture())
        view.frames.submit(pixelBuffer: first)
        #expect(shows(view.layer, first))
        // This window was never on screen, so its state says covered.
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        view.frames.submit(pixelBuffer: second)
        #expect(shows(view.layer, first))
    }

    @Test("Layout and redraw leave the picture and its placement alone")
    func resize() throws {
        let view = MirrorSurfaceView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        let picture = try picture()
        view.frames.submit(pixelBuffer: picture)
        window.setContentSize(NSSize(width: 300, height: 200))
        view.needsDisplay = true
        window.layoutIfNeeded()
        window.displayIfNeeded()
        #expect(shows(view.layer, picture))
        #expect(view.layer?.contentsGravity == .resizeAspect)
    }

    /// GitHub's virtual Mac (macOS 27.0.1) draws a BT.709 picture as BT.601. No real Mac has done that yet.
    private nonisolated static let hasRealGraphics: Bool = {
        var isVirtual: Int32 = 0, size = MemoryLayout<Int32>.size
        sysctlbyname("kern.hv_vmm_present", &isVirtual, &size, nil, 0)
        return isVirtual == 0 && MTLCreateSystemDefaultDevice() != nil
    }()

    @Test("Pictures are upright, centred with black bars, and in the colours they name", .enabled(if: hasRealGraphics))
    func rendering() throws {
        let view = MirrorSurfaceView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        view.frames.submit(pixelBuffer: try picture())
        let device = try #require(MTLCreateSystemDefaultDevice())
        let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 200, height: 100, mipmapped: false)
        description.usage = [.renderTarget, .shaderRead]
        description.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: description))
        let space = try #require(CGColorSpace(name: CGColorSpace.itur_709))
        let queue = try #require(device.makeCommandQueue())
        // Core Animation's own renderer, drawing into a texture instead of the screen.
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: space, kCARendererMetalCommandQueue: queue])
        CATransaction.begin()
        renderer.layer = view.layer
        renderer.bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        CATransaction.commit()
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        // Runs after the renderer's own commands on the same queue.
        let fence = try #require(queue.makeCommandBuffer())
        fence.commit()
        fence.waitUntilCompleted()
        /// Red, green, blue. The renderer puts the bottom row first.
        func pixel(_ x: Int, fromTop y: Int) -> [Int] {
            var bytes = [UInt8](repeating: 0, count: 4)
            texture.getBytes(&bytes, bytesPerRow: 800, from: MTLRegionMake2D(x, 99 - y, 1, 1), mipmapLevel: 0)
            return [Int(bytes[2]), Int(bytes[1]), Int(bytes[0])]
        }
        func close(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 6 } }
        #expect(close(pixel(100, fromTop: 25), [255, 0, 0]))
        #expect(close(pixel(100, fromTop: 75), [0, 0, 255]))
        #expect(close(pixel(20, fromTop: 50), [0, 0, 0]) && close(pixel(180, fromTop: 50), [0, 0, 0]))
    }
}
