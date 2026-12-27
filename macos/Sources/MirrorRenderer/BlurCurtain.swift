import CoreVideo
import QuartzCore

/// The blur over the picture while the phone's display takes another size, and before and after a session.
/// It copies what iPhone Mirroring shows when it connects, measured frame by frame: the old picture gives
/// way to the new one, both blurred, and the blur shrinks to nothing in 0.6 s.
///
/// Each layer holds a more blurred copy than the one under it. Fading them one after the other looks
/// like one blur that grows or shrinks. Core Animation does that alone, without a timer here.
final class BlurCurtain {
    static let closingTime = 0.25
    static let openingTime = 0.6
    /// A connection that broke, and came back.
    static let lossTime = 0.2, returnTime = 0.15
    /// Of the opening: the old picture is gone after this.
    private static let changeTime = 0.3

    let layer = CALayer()
    private let copies: [CALayer]
    /// The most blurred copy of the picture that goes, over all others. So they can already follow the new one.
    private let old = CALayer()
    /// `old` covers everything.
    private var keepsOld = false

    init() {
        copies = (0..<BlurredCopies.count).map { _ in CALayer() }
        for each in copies + [old] {
            each.opacity = 0
            layer.addSublayer(each)
        }
        for each in [layer, old] + copies {
            each.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            each.contentsGravity = .resize
            // Otherwise each step of a dragged edge would start an animation of its own.
            each.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "opacity": NSNull()]
        }
    }

    /// Blurs `picture` step by step, from how blurred it is now.
    func close(over picture: CVPixelBuffer, during time: Double = closingTime) {
        show(picture)
        let step = time / Double(copies.count)
        for (index, copy) in copies.enumerated() {
            fade(copy, from: strength(copy), to: 1, after: Double(index) * step, during: step)
        }
    }

    /// Covers everything with a blurred `picture` at once. `open` takes it away.
    func cover(with picture: CVPixelBuffer) {
        show(picture)
        for each in copies + [old] {
            each.removeAllAnimations()
            each.opacity = 0
        }
        copies.last?.opacity = 1
        old.contents = copies.last?.contents
        old.opacity = 1
        keepsOld = true
    }

    /// Covers everything with `image`, which is blurred already. `open` takes it away.
    func cover(with image: CGImage) {
        for each in copies + [old] {
            each.removeAllAnimations()
            each.opacity = 0
        }
        copies.last?.contents = image
        copies.last?.opacity = 1
        old.contents = image
        old.opacity = 1
        keepsOld = true
    }

    /// The blurred picture stays as it is, whatever comes under it, until `open`.
    func keep() {
        guard !keepsOld, let top = copies.last else { return }
        old.contents = top.contents
        // The blur may still be growing.
        fade(old, from: strength(top), to: 1, after: 0, during: Self.closingTime / Double(copies.count))
        keepsOld = true
    }

    /// Changes to `picture` and takes the blur away. `delay`: the time that something else still covers it.
    func open(on picture: CVPixelBuffer, after delay: Double = 0, during opening: Double = openingTime) {
        let covers = keepsOld
        let start = copies.last.map(strength) ?? 0
        if !covers { old.contents = copies.last?.contents }
        show(picture)
        fade(old, from: covers ? 1 : start, to: 0, after: delay, during: min(Self.changeTime, opening))
        // The blur shrinks at an even speed, and each copy has half the blur of the one above it.
        var begin = delay, left = opening
        for (index, copy) in copies.enumerated().reversed() {
            let time = index == 0 ? left : left / 2
            fade(copy, from: covers ? 1 : strength(copy), to: 0, after: begin, during: time)
            begin += time
            left -= time
        }
        keepsOld = false
    }

    /// Blurs `picture` instead of the one before, as much as now.
    func show(_ picture: CVPixelBuffer) {
        let images = BlurredCopies.of(picture)
        for (index, copy) in copies.enumerated() { copy.contents = index < images.count ? images[index] : nil }
    }

    /// How much of a copy is on screen now.
    private func strength(_ copy: CALayer) -> Float { copy.presentation()?.opacity ?? copy.opacity }

    private func fade(_ copy: CALayer, from start: Float, to opacity: Float, after delay: Double, during time: Double) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = start
        fade.toValue = opacity
        fade.beginTime = copy.convertTime(CACurrentMediaTime(), from: nil) + delay
        fade.duration = time
        // Until it starts, the copy stays as it is now.
        fade.fillMode = .backwards
        copy.opacity = opacity
        copy.add(fade, forKey: "opacity")
    }
}
