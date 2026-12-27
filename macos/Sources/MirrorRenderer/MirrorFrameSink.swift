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

    private enum Blur { case none, held, untilNewSize, untilRest, untilHome }
    private var blur = Blur.none
    /// While `untilRest`.
    private var rest: LayoutRest?
    /// The app that goes Home, and Home as it was before, for the wait until the phone shows it.
    private var leaving: PictureSample?
    private var home: PictureSample?
    /// Until this time the blur gets less, and follows the pictures.
    private var opensUntil = 0.0
    /// What the blurred copies show.
    private var blurred: PictureSample?
    /// Tests replace it.
    var now: () -> Double = CACurrentMediaTime
    /// Made for the first change of size, since many windows never have one.
    private lazy var curtain: BlurCurtain = {
        let curtain = BlurCurtain()
        curtain.layer.frame = layer.bounds
        layer.addSublayer(curtain.layer)
        return curtain
    }()

    /// Shows the same pictures, for an app that moves over the window.
    private var twin: CALayer?
    /// Stays on screen while the window waits to turn, and what ends the wait.
    private var kept: CVPixelBuffer?
    private var awaited = CGSize.zero
    private var onAwaited: (@Sendable () -> Void)?

    private static let fadeTime = 0.15
    /// The time in which the connect screen gives way to the first picture.
    private static let coveredTime = 0.2
    /// A smaller part of the points is noise, or nothing that a blur would show.
    private static let leastChange = 0.002
    /// More than this part of the points changed: another screen.
    private static let otherScreen = 0.25

    init(layer: CALayer) { self.layer = layer }

    /// Shows `pixelBuffer` at once, from the calling thread. While the window is covered it only
    /// replaces the picture that `setVisible(true)` will show.
    public func submit(pixelBuffer: CVPixelBuffer) {
        lock.withLock {
            guard !closed else { return }
            newest = pixelBuffer
            if visible, kept == nil { return present(pixelBuffer) }
            showTwin(pixelBuffer)
            if kept != nil, Self.size(of: pixelBuffer) == awaited { tellAwaited() }
        }
    }

    public func setVisible(_ now: Bool) {
        lock.withLock {
            guard now != visible else { return }
            visible = now
            if now, kept == nil, let newest { present(newest) }
        }
    }

    // The display on its side

    /// Keeps the picture on screen, and runs `came` once when one of `size` has arrived. False when it is there
    /// already, or nothing is: then nothing is kept.
    package func freeze(until size: CGSize, _ came: @escaping @Sendable () -> Void) -> Bool {
        lock.withLock {
            guard !closed, let newest, Self.size(of: newest) != size else { return false }
            if kept == nil { kept = newest }
            (awaited, onAwaited) = (size, came)
            return true
        }
    }

    /// The picture that `freeze` keeps.
    package var frozen: CVPixelBuffer? { lock.withLock { kept } }

    /// Pictures show again, the newest one at once. `isBlurred`: behind a blur, until all in them has come to rest.
    /// Android plays its own turn in the first pictures of a display that it turned.
    package func thaw(isBlurred: Bool = false) {
        lock.withLock {
            let wasKept = kept != nil
            (kept, awaited, onAwaited) = (nil, .zero, nil)
            guard !closed, let newest else { return }
            if isBlurred {
                change { curtain.cover(with: newest) }
                (blur, rest) = (.untilRest, LayoutRest(newest, at: now()))
            }
            if visible, wasKept { present(newest) }
        }
    }

    /// The newest picture, very blurred.
    package var blurredPicture: CGImage? { shown.flatMap { BlurredCopies.of($0).last } }

    private func tellAwaited() {
        let came = onAwaited
        onAwaited = nil
        came?()
    }

    private static func size(of picture: CVPixelBuffer) -> CGSize {
        CGSize(width: CVPixelBufferGetWidth(picture), height: CVPixelBufferGetHeight(picture))
    }

    private func showTwin(_ picture: CVPixelBuffer) {
        guard let twin, let surface = CVPixelBufferGetIOSurface(picture)?.takeUnretainedValue() else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        twin.contents = surface
        CATransaction.commit()
        CATransaction.flush()
    }

    // A change of the display's size

    /// The window takes another size: blurs the last picture, which no longer fits. Pictures in the old
    /// size stay behind the blur.
    /// `isLost`: the connection broke, which goes faster.
    func hold(isLost: Bool = false) {
        lock.withLock {
            guard !closed, visible, let newest else { return }
            if blur == .none { change { curtain.close(over: newest, during: isLost ? BlurCurtain.lossTime : BlurCurtain.closingTime) } }
            blur = .held
        }
    }

    /// The phone was asked for `wanted`. The first picture in another size than now begins the end of the
    /// blur: Android still moves the apps around in it, so the blur stays until they are in their places.
    func release(at wanted: CGSize) {
        lock.withLock {
            guard blur != .none else { return }
            if size != wanted { blur = .untilNewSize } else if blur != .untilHome { endBlur() }
        }
    }

    /// Ends the blur with the newest picture, whatever its size is. Not on the way Home: the newest picture may
    /// still be the old app, and `stopAwaitingHome` is the end of that.
    func releaseNow(isBack: Bool = false) {
        lock.withLock { if blur != .none, blur != .untilHome { endBlur(during: isBack ? BlurCurtain.returnTime : BlurCurtain.openingTime) } }
    }

    /// The picture comes out from behind the connect screen: blurred at first, then sharp.
    func sharpen() {
        lock.withLock {
            guard let newest, !closed else { return }
            change {
                curtain.cover(with: newest)
                open(on: newest, after: Self.coveredTime)
            }
        }
    }

    // The way Home

    /// The app on screen goes Home. Its pictures are not what comes next.
    func leaveApp() {
        lock.withLock { leaving = newest.flatMap { PictureSample($0) } }
    }

    /// Shows `cover` until the phone shows Home, which then comes out of the blur. `home`: how it looked before.
    func awaitHome(behind cover: CGImage, like home: PictureSample?) {
        lock.withLock {
            guard !closed, let newest else { return }
            self.home = home
            change { curtain.cover(with: cover) }
            if isHome(newest) { change { open(on: newest) } } else { blur = .untilHome }
        }
    }

    /// The phone shows no Home, or one that looks like the app.
    func stopAwaitingHome() {
        lock.withLock { if blur == .untilHome { endBlur() } }
    }

    /// Android sends more pictures of the app before Home, and some of the change between them.
    private func isHome(_ picture: CVPixelBuffer) -> Bool {
        guard let leaving, let sample = PictureSample(picture) else { return true }
        let change = sample.change(from: leaving)
        return home.map { sample.change(from: $0) < change } ?? (change > Self.otherScreen)
    }

    var isBlurred: Bool { lock.withLock { blur != .none } }

    private func endBlur(during time: Double = BlurCurtain.openingTime) {
        blur = .none
        guard let newest, !closed else { return }
        change { open(on: newest, during: time) }
    }

    private func open(on picture: CVPixelBuffer, after delay: Double = 0, during time: Double = BlurCurtain.openingTime) {
        (blur, rest) = (.none, nil)
        curtain.open(on: picture, after: delay, during: time)
        opensUntil = now() + delay + time
        blurred = PictureSample(picture)
    }

    /// The blurred copies show what the sharp picture under them shows. Otherwise something that moves
    /// meanwhile would jump at the end.
    private func follow(_ picture: CVPixelBuffer) {
        guard let sample = PictureSample(picture) else { return }
        if let blurred, sample.change(from: blurred) < Self.leastChange { return }
        blurred = sample
        curtain.show(picture)
    }

    private func change(_ work: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        work()
        CATransaction.commit()
        CATransaction.flush()
    }

    /// `twin` shows each picture too, from now until the next call. Nil ends it.
    package func copy(to twin: CALayer?) {
        lock.withLock {
            self.twin = twin
            guard let twin, let newest, let surface = CVPixelBufferGetIOSurface(newest)?.takeUnretainedValue() else { return }
            twin.contents = surface
        }
    }

    /// The newest picture. The checks on a real phone save it.
    package var shown: CVPixelBuffer? { lock.withLock { newest } }

    /// Drops the last picture and ignores later ones.
    public func close() {
        lock.withLock {
            closed = true
            newest = nil
            kept = nil
        }
    }

    private func present(_ picture: CVPixelBuffer) {
        guard let surface = CVPixelBufferGetIOSurface(picture)?.takeUnretainedValue() else { return }
        let old = size
        size = CGSize(width: CVPixelBufferGetWidth(picture), height: CVPixelBufferGetHeight(picture))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if size != old, blur == .untilNewSize || blur == .untilRest {
            (blur, rest) = (.untilRest, LayoutRest(picture, at: now()))
            curtain.keep()
        } else if blur == .untilRest {
            if rest?.came(picture, at: now()) != false { open(on: picture) }
        } else if size != old, old != .zero, blur == .none {
            // The display has another size and the apps another layout. Reduce Motion allows a fade.
            let fade = CATransition()
            fade.type = .fade
            fade.duration = Self.fadeTime
            layer.add(fade, forKey: kCATransition)
        }
        if blur == .untilHome, isHome(picture) { open(on: picture) }
        if blur == .none, now() < opensUntil { follow(picture) }
        layer.contents = surface
        twin?.contents = surface
        CATransaction.commit()
        // A thread without a run loop has nothing else that sends the change to the screen.
        CATransaction.flush()
    }
}
