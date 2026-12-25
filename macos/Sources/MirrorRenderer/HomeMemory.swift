import CoreGraphics
import CoreVideo
import Foundation

/// Mirror Home as it looked before an app covered it. The window shows it, blurred, while the phone brings
/// Home back.
package struct HomeStill {
    package let blurred: CGImage
    let sample: PictureSample
}

/// Remembers the last picture of Home that stood still. `PictureWatch` gives it the pictures.
package final class HomeMemory: @unchecked Sendable {
    /// A picture counts after this time: before, an app may already grow over it.
    static let rest = 0.5
    /// More than this part of the points changed: the app list or a folder covers Home. It closes by itself
    /// before Home comes back.
    static let covered = 0.4

    private struct Seen {
        let picture: CVPixelBuffer
        let sample: PictureSample
        let time: Double
    }

    private let lock = NSLock()
    private var isHome = false
    /// The first picture that counted since Home came to the front.
    private var clear: PictureSample?
    private var seen: Seen?
    private var kept: Seen?
    private var still: HomeStill?

    package func front(isHome new: Bool, at time: Double = ProcessInfo.processInfo.systemUptime) {
        lock.withLock {
            guard new != isHome else { return }
            keep(at: time)
            (isHome, seen, clear) = (new, nil, nil)
        }
    }

    func looked(_ picture: CVPixelBuffer, _ sample: PictureSample, at time: Double) {
        lock.withLock {
            guard isHome else { return }
            keep(at: time)
            seen = Seen(picture: picture, sample: sample, time: time)
        }
    }

    private func keep(at time: Double) {
        guard let seen, time - seen.time >= Self.rest else { return }
        self.seen = nil
        if let clear, seen.sample.change(from: clear) > Self.covered { return }
        if clear == nil { clear = seen.sample }
        (kept, still) = (seen, nil)
    }

    /// To compare a picture with. Nil until Home stood still once.
    var sample: PictureSample? { lock.withLock { kept?.sample } }

    /// Nil until Home stood still once. The first call after a change blurs it, which takes a few ms.
    package var last: HomeStill? {
        lock.withLock {
            if still == nil, let kept, let blurred = BlurredCopies.of(kept.picture).last {
                still = HomeStill(blurred: blurred, sample: kept.sample)
            }
            return still
        }
    }
}
