import CoreGraphics
import CoreVideo
import Foundation

/// What the window's own bars need to know about the picture.
package struct PictureGlance: Equatable, Sendable {
    /// Nothing but black. Android shows a protected screen so.
    package var isBlack = false
    /// Letters on the top or the bottom edge have to be dark.
    package var topIsLight = false
    package var bottomIsLight = false

    package init(isBlack: Bool = false, topIsLight: Bool = false, bottomIsLight: Bool = false) {
        (self.isBlack, self.topIsLight, self.bottomIsLight) = (isBlack, topIsLight, bottomIsLight)
    }
}

/// Looks at the picture five times a second at most, and once more after the last one. A still picture
/// costs nothing.
package final class PictureWatch: @unchecked Sendable {
    static let pause = 0.2

    private let lock = NSLock()
    private let onChange: @Sendable (PictureGlance) -> Void
    private var lastLook = -Double.infinity
    /// The picture for the look that is planned. Nil: none is planned.
    private var waiting: CVPixelBuffer?
    private var glance: PictureGlance?
    package let home = HomeMemory()
    /// The last picture with something in it.
    private var clear: CVPixelBuffer?

    /// `onChange` runs on any thread.
    package init(onChange: @escaping @Sendable (PictureGlance) -> Void) { self.onChange = onChange }

    package func came(_ picture: CVPixelBuffer) {
        let time = ProcessInfo.processInfo.systemUptime
        let looksNow = lock.withLock {
            if waiting != nil {
                waiting = picture
                return false
            }
            let rest = lastLook + Self.pause - time
            if rest <= 0 {
                lastLook = time
                return true
            }
            waiting = picture
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + rest) { [weak self] in self?.lookAtWaiting() }
            return false
        }
        if looksNow { look(at: picture) }
    }

    /// The next look reports in any case: a new session knows nothing.
    package func reset() { lock.withLock { glance = nil } }

    /// The last picture that showed something, very blurred. An app that leaves the display leaves it black.
    package var blurredPicture: CGImage? { lock.withLock { clear }.flatMap { BlurredCopies.of($0).last } }

    private func lookAtWaiting() {
        let picture = lock.withLock {
            defer { waiting = nil }
            lastLook = ProcessInfo.processInfo.systemUptime
            return waiting
        }
        if let picture { look(at: picture) }
    }

    private func look(at picture: CVPixelBuffer) {
        guard let sample = PictureSample(picture) else { return }
        home.looked(picture, sample, at: ProcessInfo.processInfo.systemUptime)
        let isNew = lock.withLock {
            let new = sample.glance(after: glance)
            if !new.isBlack { clear = picture }
            defer { glance = new }
            return new == glance ? nil : new
        }
        if let isNew { onChange(isNew) }
    }
}
