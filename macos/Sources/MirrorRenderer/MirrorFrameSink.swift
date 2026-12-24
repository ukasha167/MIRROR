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
        if size != old, old != .zero {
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
