import AppKit
import Metal
import QuartzCore

/// The backdrop with slow waves of bent light. It draws only while it moves. At rest it shows the still
/// picture, and with Reduce Motion it never moves.
final class WaveView: NSView {
    /// Tests replace it.
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private let metal = CAMetalLayer()
    private var pipeline: MTLRenderPipelineState?
    private var queue: MTLCommandQueue?
    private var texture: MTLTexture?
    private var link: CADisplayLink?
    /// How strong the waves are now, and how strong they shall be. They calm down as the phone comes closer.
    private var strength: Float = 0
    private var wanted: Float = 0
    private var phase: Float = 0
    private var last: CFTimeInterval = 0
    private var isInView = true

    var backdrop: Backdrop? { didSet { takeBackdrop() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspectFill
        layer?.masksToBounds = true
        layerContentsRedrawPolicy = .never
        metal.isHidden = true
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        metal.actions = ["bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
        layer?.addSublayer(metal)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// 0: still. 1: far from done.
    func move(_ strength: Double) {
        wanted = reducesMotion() ? 0 : Float(min(max(strength, 0), 1))
        startIfNeeded()
    }

    /// The window is covered or minimised.
    func setInView(_ isInView: Bool) {
        self.isInView = isInView
        if isInView { startIfNeeded() } else { stop() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() } else { startIfNeeded() }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metal.frame = bounds
        // The picture is blurred, so one pixel for each point is enough on a Retina screen too.
        metal.drawableSize = CGSize(width: max(1, bounds.width), height: max(1, bounds.height))
        CATransaction.commit()
    }

    private func takeBackdrop() {
        layer?.contents = backdrop?.image
        texture = nil
        startIfNeeded()
    }

    // MARK: - Drawing

    private func startIfNeeded() {
        guard link == nil, wanted > 0, isInView, window != nil, backdrop != nil, prepare() else { return }
        last = 0
        let link = displayLink(target: self, selector: #selector(tick))
        // Slow waves look the same at 30 pictures a second.
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stop() {
        link?.invalidate()
        link = nil
        metal.isHidden = true
    }

    @objc private func tick(_ link: CADisplayLink) {
        let time = last == 0 ? 0 : Float(min(link.timestamp - last, 0.1))
        last = link.timestamp
        phase += time
        // Half of the way in 0.35 s, whatever the frame rate is.
        strength += (wanted - strength) * (1 - exp(-2 * time))
        if wanted == 0, strength < 0.004 {
            strength = 0
            return stop()
        }
        if draw(), metal.isHidden { metal.isHidden = false }
    }

    private func draw() -> Bool {
        guard let pipeline, let texture, let drawable = metal.nextDrawable(), let buffer = queue?.makeCommandBuffer() else { return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
        // As `resizeAspectFill` cuts the still picture.
        let (view, picture) = (Float(bounds.width / max(bounds.height, 1)), Float(texture.width) / Float(texture.height))
        var values = SIMD4<Float>(phase, strength, min(1, view / picture), min(1, picture / view))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentBytes(&values, length: MemoryLayout.size(ofValue: values), index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
        return true
    }

    /// False without Metal, or when the shader does not compile. The still picture stays then.
    private func prepare() -> Bool {
        if pipeline == nil {
            guard let device = MTLCreateSystemDefaultDevice(), let library = try? device.makeLibrary(source: Self.shader, options: nil) else { return false }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "corner")
            descriptor.fragmentFunction = library.makeFunction(name: "waves")
            descriptor.colorAttachments[0].pixelFormat = metal.pixelFormat
            metal.device = device
            queue = device.makeCommandQueue()
            pipeline = try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        if texture == nil { texture = backdrop.flatMap { makeTexture($0.image) } }
        return pipeline != nil && texture != nil
    }

    private func makeTexture(_ image: CGImage) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: image.width, height: image.height, mipmapped: false)
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let texture = metal.device?.makeTexture(descriptor: descriptor), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: space, bitmapInfo: info) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = context.data else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0, withBytes: data, bytesPerRow: context.bytesPerRow)
        return texture
    }

    /// Three long waves push the picture aside, as thick uneven glass does. Where they are steep, light
    /// gathers. `values`: time, strength, and the part of the picture's width and height that is in view.
    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Corner { float4 position [[position]]; float2 at; };
    vertex Corner corner(uint number [[vertex_id]]) {
        float2 at = float2(number & 1, number >> 1);
        return { float4(at * 2 - 1, 0, 1), float2(at.x, 1 - at.y) };
    }
    fragment float4 waves(Corner in [[stage_in]], texture2d<float> picture [[texture(0)]], constant float4 &values [[buffer(0)]]) {
        constexpr sampler smooth(filter::linear, address::mirrored_repeat);
        float time = values.x, strength = values.y;
        float2 at = in.at;
        float first = at.y * 7.0 + at.x * 2.5 - time * 0.9;
        float second = at.y * 4.0 - at.x * 5.0 + time * 0.6;
        float third = at.y * 11.0 + at.x * 3.0 + time * 0.45;
        float2 push = float2(sin(first) + 0.6 * sin(third), 0.7 * cos(second) + 0.4 * sin(third)) * 0.045 * strength;
        float light = (cos(first) * 0.6 + cos(second) * 0.4) * 0.055 * strength;
        float2 from = (at + push - 0.5) * values.zw + 0.5;
        return float4(saturate(picture.sample(smooth, from).rgb + light), 1);
    }
    """
}
