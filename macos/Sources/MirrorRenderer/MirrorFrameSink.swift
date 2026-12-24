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
    private var closed = false

    init(layer: CALayer) { self.layer = layer }

    /// Shows `pixelBuffer` at once, from the calling thread.
    public func submit(pixelBuffer: CVPixelBuffer) {
        lock.withLock {
            guard !closed else { return }
            newest = pixelBuffer
            present(pixelBuffer)
        }
    }

    /// Drops the last picture and ignores later ones.
    public func close() {
        lock.withLock {
            closed = true
            newest = nil
        }
    }

    private func present(_ picture: CVPixelBuffer) {
        guard let surface = CVPixelBufferGetIOSurface(picture)?.takeUnretainedValue() else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = surface
        CATransaction.commit()
        // A thread without a run loop has nothing else that sends the change to the screen.
        CATransaction.flush()
    }
}
