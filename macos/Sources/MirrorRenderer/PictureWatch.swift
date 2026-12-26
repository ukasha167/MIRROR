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
    /// The top edge is light and dark, so letters of either colour are hard to read somewhere.
    package var topIsMixed = false

    package init(isBlack: Bool = false, topIsLight: Bool = false, bottomIsLight: Bool = false, topIsMixed: Bool = false) {
        (self.isBlack, self.topIsLight, self.bottomIsLight, self.topIsMixed) = (isBlack, topIsLight, bottomIsLight, topIsMixed)
    }
}

/// Looks at the picture five times a second at most, and once more after the last one. A still picture
/// costs nothing.
package final class PictureWatch: @unchecked Sendable {
    static let pause = 0.2
    /// More than this part of the points changed: an app instead of Home.
    private static let otherScreen = 0.12
    /// Of an app that looks much like Home.
    private static let anyChange = 0.01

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
        checkArrival(picture)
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

    // An app that starts

    /// Until the first picture of the app, each one is compared with Home and with what the display showed before.
    /// The video is later than the phone's news: Home may still come after the next app was asked for.
    private var arrival: (before: PictureSample?, least: Double, tell: @Sendable () -> Void)?

    /// `tell` runs once, on any thread, with the first picture that looks like neither Home nor `before`. Nil, or
    /// `isSameApp`, for an app that was the last one on the display: only Home counts then, once it is known.
    package func awaitApp(after before: CVPixelBuffer?, isSameApp: Bool = false, tell: @escaping @Sendable () -> Void) {
        let sample = isSameApp && home.sample != nil ? nil : before.flatMap { PictureSample($0) }
        lock.withLock { arrival = (sample, Self.otherScreen, tell) }
    }

    /// The app is in front, so from now on a small change is enough. `newest` may show it already.
    package func awaitAnyChange(newest: CVPixelBuffer?) {
        lock.withLock { arrival?.least = Self.anyChange }
        if let newest { checkArrival(newest) }
    }

    package func stopAwaitingApp() { lock.withLock { arrival = nil } }

    private func checkArrival(_ picture: CVPixelBuffer) {
        guard let waiting = lock.withLock({ arrival }), let sample = PictureSample(picture), !sample.isEmpty else { return }
        for other in [waiting.before, home.sample] {
            if let other, sample.change(from: other) < waiting.least { return }
        }
        let tell = lock.withLock {
            defer { arrival = nil }
            return arrival?.tell
        }
        tell?()
    }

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
