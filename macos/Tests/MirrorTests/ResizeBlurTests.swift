import AppKit
import CoreVideo
import QuartzCore
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The blur over the picture while the phone's display takes another size. No window goes on screen.
@MainActor
@Suite("Blur while the display changes its size", .timeLimit(.minutes(1)))
struct ResizeBlurTests {
    private func picture(_ width: Int = 64) throws -> CVPixelBuffer { try MirrorFrameSinkTests.picture(width: width) }

    /// How strong each copy over `layer` is once its animation ended. Empty before the first blur.
    private func blur(over layer: CALayer?) -> [Float] { layer?.sublayers?.first?.sublayers?.prefix(BlurredCopies.count).map(\.opacity) ?? [] }

    /// The least blurred copy.
    private func copy(over layer: CALayer?) -> CGImage? {
        guard let contents = layer?.sublayers?.first?.sublayers?.first?.contents else { return nil }
        return (contents as! CGImage)
    }

    private func colour(_ image: CGImage, x: Int, y: Int) throws -> (red: Int, green: Int, blue: Int) {
        let data = try #require(image.dataProvider?.data as Data?)
        let at = y * image.bytesPerRow + x * 4
        return (Int(data[at + 1]), Int(data[at + 2]), Int(data[at + 3]))
    }

    @Test("Four copies, each half as large as the one before, in the picture's colours")
    func copies() throws {
        let images = BlurredCopies.of(try picture())
        #expect(images.map(\.width) == [16, 8, 4, 2] && images.map(\.height) == [16, 8, 4, 2])
        let first = try #require(images.first)
        let (top, bottom) = (try colour(first, x: 8, y: 0), try colour(first, x: 8, y: 15))
        #expect(top.red > 200 && top.green < 60 && top.blue < 60)
        #expect(bottom.blue > 200 && bottom.green < 60 && bottom.red < 60)
        // Where red and blue meet, the blur mixes them.
        let middle = try colour(first, x: 8, y: 8)
        #expect((40...215).contains(middle.red) && (40...215).contains(middle.blue))
    }

    @Test("A picture in a format that the decoder does not make gives no copies")
    func otherFormat() {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &made)
        #expect(made.map { BlurredCopies.of($0).isEmpty } == true)
    }

    @Test("Pictures in the old size stay behind the blur. It ends when nothing large moves in the new size")
    func newSize() throws {
        let layer = CALayer()
        let frames = MirrorFrameSink(layer: layer)
        frames.hold()
        #expect(!frames.isBlurred && layer.sublayers == nil)
        frames.submit(pixelBuffer: try picture())
        frames.hold()
        #expect(frames.isBlurred && blur(over: layer) == [1, 1, 1, 1])
        // During the drag a late picture of another size does not end it either.
        frames.submit(pixelBuffer: try picture(96))
        #expect(frames.isBlurred)
        frames.release(at: CGSize(width: 128, height: 64))
        frames.submit(pixelBuffer: try picture(96))
        #expect(frames.isBlurred && blur(over: layer) == [1, 1, 1, 1])
        // Android still moves its apps to their new places.
        for moved in [false, true, false, true] {
            frames.submit(pixelBuffer: try MirrorFrameSinkTests.picture(width: 128, moved: moved))
            #expect(frames.isBlurred && blur(over: layer) == [1, 1, 1, 1])
        }
        frames.submit(pixelBuffer: try MirrorFrameSinkTests.picture(width: 128, moved: true))
        #expect(frames.isBlurred, "one calm picture may be a repeated one")
        frames.submit(pixelBuffer: try MirrorFrameSinkTests.picture(width: 128, moved: true))
        #expect(!frames.isBlurred && blur(over: layer) == [0, 0, 0, 0])
    }

    @Test("A film never rests, so the blur ends after a time")
    func film() throws {
        let frames = MirrorFrameSink(layer: CALayer())
        var time = 10.0
        frames.now = { time }
        frames.submit(pixelBuffer: try picture())
        frames.hold()
        frames.release(at: CGSize(width: 128, height: 64))
        for number in 0..<4 {
            frames.submit(pixelBuffer: try MirrorFrameSinkTests.picture(width: 128, moved: number % 2 == 1))
            #expect(frames.isBlurred)
            time += 0.1
        }
        time += 0.05
        frames.submit(pixelBuffer: try picture(128))
        #expect(!frames.isBlurred)
    }

    @Test("While the blur goes, it shows what the picture under it shows, and costs nothing afterwards")
    func follows() throws {
        let layer = CALayer()
        let frames = MirrorFrameSink(layer: layer)
        var time = 10.0
        frames.now = { time }
        frames.submit(pixelBuffer: try picture())
        frames.sharpen()
        let first = try #require(copy(over: layer))
        frames.submit(pixelBuffer: try picture())
        #expect(copy(over: layer) === first, "the same picture needs no new copies")
        frames.submit(pixelBuffer: try MirrorFrameSinkTests.picture(moved: true))
        let second = try #require(copy(over: layer))
        #expect(try colour(first, x: 8, y: 0).red > 200 && colour(second, x: 8, y: 0).blue > 200)
        time += 1
        frames.submit(pixelBuffer: try picture())
        #expect(copy(over: layer) === second)
    }

    @Test("A drag back to the size of the picture ends it at once, and so does a phone that sends nothing")
    func noNewSize() throws {
        let layer = CALayer()
        let frames = MirrorFrameSink(layer: layer)
        frames.submit(pixelBuffer: try picture())
        frames.hold()
        frames.release(at: CGSize(width: 64, height: 64))
        #expect(!frames.isBlurred && blur(over: layer) == [0, 0, 0, 0])
        frames.hold()
        frames.release(at: CGSize(width: 128, height: 64))
        #expect(frames.isBlurred)
        frames.releaseNow()
        #expect(!frames.isBlurred && blur(over: layer) == [0, 0, 0, 0])
    }

    @Test("With Reduce Motion there is no blur")
    func reduceMotion() throws {
        let view = MirrorSurfaceView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        view.frames.submit(pixelBuffer: try picture())
        view.reducesMotion = { true }
        view.holdPicture()
        #expect(!view.frames.isBlurred)
        view.reducesMotion = { false }
        view.holdPicture()
        #expect(view.frames.isBlurred)
    }

    @Test("In a window whose display follows it, the picture and the touches fill the view")
    func fillsView() {
        let view = MirrorSurfaceView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        view.videoSize = CGSize(width: 100, height: 100)
        #expect(view.videoRect == CGRect(x: 100, y: 0, width: 100, height: 100))
        view.fillsView = true
        #expect(view.videoRect == view.bounds && view.layerContentsPlacement == .scaleAxesIndependently)
    }

    @Test("A drag of the window's edge blurs the picture. Cmd-plus, which keeps the apps' layout, does not")
    func window() throws {
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "SER1", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "/usr/bin/false", serverPath: "",
            mode: .defaultDesk, app: nil, phoneShape: true, phoneSize: CGSize(width: 411, height: 891),
            session: MirrorWindowStatusTests.FakeSession(followsPhone: true, hasHome: true, hasTasks: true))
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        window.sizeDeskWindow()
        window.startSession()
        window.received(.live)
        window.surface.reducesMotion = { false }
        window.surface.frames.submit(pixelBuffer: try picture())
        window.perform(.smaller)
        #expect(!window.surface.frames.isBlurred)
        window.window.setContentSize(ChromeEdges.pill.window(for: CGSize(width: 600, height: 700)))
        #expect(window.surface.frames.isBlurred && window.surface.fillsView)
    }
}
