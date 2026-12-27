import AppKit
import Testing
@testable import MirrorDesk

/// What one sees through a piece of glass, pixel by pixel. A Mac without Metal has nothing to check here.
@MainActor
@Suite("Liquid Glass", .timeLimit(.minutes(1)))
struct GlassTests {
    private static let scene = CGSize(width: 340, height: 740)
    private static let piece = GlassLens.Piece(frame: CGRect(x: 12, y: 640, width: 316, height: 82), scene: scene, corner: 36, scale: 2, zoom: 0.82)

    /// Grey stripes, upright and flat, so each colour in the result comes from the glass.
    private static func stripes() throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 680, height: 1480, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(gray: 0.2, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 680, height: 1480))
        context.setFillColor(gray: 0.8, alpha: 1)
        for line in stride(from: 0, to: 1480, by: 40) {
            context.fill(CGRect(x: line, y: 0, width: 14, height: 1480))
            context.fill(CGRect(x: 0, y: line, width: 680, height: 14))
        }
        return try #require(context.makeImage())
    }

    private func pixels(_ image: CGImage) throws -> (Int, Int) -> [Int] {
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let all = Array(UnsafeBufferPointer(start: bytes, count: image.width * image.height * 4))
        let width = image.width
        return { x, y in (0..<4).map { Int(all[(y * width + x) * 4 + $0]) } }
    }

    @Test("The edge splits light into colours, the middle does not, and there is nothing beside the round corner")
    func colours() throws {
        guard let lens = GlassLens.shared else { return }
        let image = try #require(lens.picture(of: Self.piece, before: Self.stripes()))
        #expect(image.width == 632 && image.height == 164)
        let at = try pixels(image)
        func fringe(_ y: Int) -> Int { (100..<532).map { abs(at($0, y)[0] - at($0, y)[2]) }.max() ?? 0 }
        #expect((0..<100).map { fringe(4 + $0 / 5) }.max() ?? 0 > 40)
        #expect(fringe(82) < 6)
        #expect(at(0, 0)[3] == 0 && at(631, 163)[3] == 0 && at(316, 82)[3] == 255)
    }

    @Test("Glass at rest is not drawn again, and with Reduce Transparency it is a blurred part of the wallpaper")
    func panel() throws {
        guard GlassLens.shared != nil else { return }
        let before = GlassPanel.reducesTransparency
        defer { GlassPanel.reducesTransparency = before }
        GlassPanel.reducesTransparency = { false }
        let scene = NSView(frame: CGRect(origin: .zero, size: Self.scene)), panel = GlassPanel()
        panel.scene = scene
        scene.addSubview(panel)
        panel.frame = CGRect(x: 12, y: 18, width: 316, height: 82)
        panel.corner = 36
        let picture = try Self.stripes()
        panel.show(picture, blurred: picture)
        panel.layoutSubtreeIfNeeded()
        #expect(panel.isGlass)
        func shown() -> AnyObject? { panel.layer?.sublayers?.first?.contents.map { $0 as AnyObject } }
        let first = try #require(shown())
        panel.needsLayout = true
        panel.layoutSubtreeIfNeeded()
        #expect(shown() === first)
        GlassPanel.reducesTransparency = { true }
        panel.show(picture, blurred: picture)
        panel.layoutSubtreeIfNeeded()
        #expect(!panel.isGlass && shown() === picture)
    }

    @Test("The dock shows what is behind it in a wider window too, where it only moves")
    func wideWindow() throws {
        guard GlassLens.shared != nil else { return }
        let before = GlassPanel.reducesTransparency
        defer { GlassPanel.reducesTransparency = before }
        GlassPanel.reducesTransparency = { false }
        let home = HomeView(catalog: HomeCatalog(store: TestHome.store(["Phone", "Mail"])))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = home
        home.setWallpaper(try Self.stripes())
        home.layoutSubtreeIfNeeded()
        func shown() -> AnyObject? { home.dock.layer?.sublayers?.first?.contents.map { $0 as AnyObject } }
        let (old, size) = (try #require(shown()), home.dock.frame.size)
        window.setContentSize(CGSize(width: 1100, height: 700))
        home.layoutSubtreeIfNeeded()
        #expect(home.dock.frame.size == size && home.dock.isGlass && shown() !== old)
    }

    @Test("A window that changes its size has time for its glass in each frame")
    func speed() throws {
        guard let lens = GlassLens.shared else { return }
        let picture = try Self.stripes()
        _ = lens.picture(of: Self.piece, before: picture)
        let start = ContinuousClock.now
        for turn in 1...20 {
            var piece = Self.piece
            piece.frame.size.width -= CGFloat(turn)
            _ = lens.picture(of: piece, before: picture)
        }
        let each = (ContinuousClock.now - start) / 20
        print("glass: \(each) a picture")
        #expect(each < .milliseconds(8))
    }
}
