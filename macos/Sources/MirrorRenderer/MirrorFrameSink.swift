import CoreVideo
import Foundation
import QuartzCore

/// Shows decoded pictures by setting their IOSurface as a layer's contents. Core Animation then
/// scales them and converts the colours, so there is no drawing code and no extra copy.
public final class MirrorFrameSink: @unchecked Sendable {
    private let layer: CALayer
    private let lock = NSLock()
    /// Kept so that the decoder does not reuse the surface while it is on screen.
    private var newest: CVPixelBuffer?
    /// The size of the picture on screen, in pixels.
    private var size = CGSize.zero
    private var visible = true
    private var closed = false

    private enum Blur { case none, held, untilNewSize }
    private var blur = Blur.none
    /// Made for the first change of size, since many windows never have one.
    private lazy var curtain: BlurCurtain = {
        let curtain = BlurCurtain()
        curtain.layer.frame = layer.bounds
        layer.addSublayer(curtain.layer)
        return curtain
    }()

    private static let fadeTime = 0.15

    init(layer: CALayer) { self.layer = layer }

    /// Shows `pixelBuffer` at once, from the calling thread. While the window is covered it only
    /// replaces the picture that `setVisible(true)` will show.
    public func submit(pixelBuffer: CVPixelBuffer) {
        lock.withLock {
            guard !closed else { return }
            newest = pixelBuffer
            if visible { present(pixelBuffer) }
        }
    }

    public func setVisible(_ now: Bool) {
        lock.withLock {
            guard now != visible else { return }
            visible = now
            if now, let newest { present(newest) }
        }
    }

    // A change of the display's size

    /// The window takes another size: blurs the last picture, which no longer fits. Pictures in the old
    /// size stay behind the blur.
    func hold() {
        lock.withLock {
            guard !closed, visible, let newest else { return }
            if blur == .none { change { curtain.close(over: newest) } }
            blur = .held
        }
    }

    /// The phone was asked for `wanted`. The first picture in another size than now ends the blur.
    func release(at wanted: CGSize) {
        lock.withLock {
            guard blur != .none else { return }
            if size == wanted { endBlur() } else { blur = .untilNewSize }
        }
    }

    /// Ends the blur with the newest picture, whatever its size is.
    func releaseNow() {
        lock.withLock { if blur != .none { endBlur() } }
    }

    /// The first picture of a session: blurred, and sharp after 0.6 s.
    func sharpen() {
        lock.withLock {
            guard let newest, !closed else { return }
            blur = .none
            change {
                curtain.cover(with: newest)
                curtain.open(on: newest)
            }
        }
    }

    var isBlurred: Bool { lock.withLock { blur != .none } }

    private func endBlur() {
        blur = .none
        guard let newest, !closed else { return }
        change { curtain.open(on: newest) }
    }

    private func change(_ work: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        work()
        CATransaction.commit()
        CATransaction.flush()
    }

    /// The newest picture. The checks on a real phone save it.
    package var shown: CVPixelBuffer? { lock.withLock { newest } }

    /// Drops the last picture and ignores later ones.
    public func close() {
        lock.withLock {
            closed = true
            newest = nil
        }
    }

    private func present(_ picture: CVPixelBuffer) {
        guard let surface = CVPixelBufferGetIOSurface(picture)?.takeUnretainedValue() else { return }
        let old = size
        size = CGSize(width: CVPixelBufferGetWidth(picture), height: CVPixelBufferGetHeight(picture))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if size != old, blur == .untilNewSize {
            blur = .none
            curtain.open(on: picture)
        } else if size != old, old != .zero, blur == .none {
            // The display has another size and the apps another layout. Reduce Motion allows a fade.
            let fade = CATransition()
            fade.type = .fade
            fade.duration = Self.fadeTime
            layer.add(fade, forKey: kCATransition)
        }
        layer.contents = surface
        CATransaction.commit()
        // A thread without a run loop has nothing else that sends the change to the screen.
        CATransaction.flush()
    }
}
