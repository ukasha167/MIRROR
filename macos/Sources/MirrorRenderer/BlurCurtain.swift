import CoreVideo
import QuartzCore

/// The blur over the picture while the phone's display takes another size. It copies what iPhone
/// Mirroring shows when it connects, measured frame by frame: the old picture gives way to the new one,
/// both blurred, and the blur shrinks to nothing in 0.6 s.
///
/// Each layer holds a more blurred copy than the one under it. Fading them one after the other looks
/// like one blur that grows or shrinks. Core Animation does that alone, without a timer here.
final class BlurCurtain {
    static let closingTime = 0.25
    static let openingTime = 0.6
    /// Of the opening: the old picture is gone after this.
    private static let changeTime = 0.3

    let layer = CALayer()
    private let copies: [CALayer]

    init() {
        copies = (0..<BlurredCopies.count).map { _ in CALayer() }
        for copy in copies {
            copy.opacity = 0
            layer.addSublayer(copy)
        }
        for each in [layer] + copies {
            each.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            each.contentsGravity = .resize
            // Otherwise each step of a dragged edge would start an animation of its own.
            each.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "opacity": NSNull()]
        }
    }

    /// Blurs `picture` step by step, from how blurred it is now.
    func close(over picture: CVPixelBuffer) {
        show(picture)
        let step = Self.closingTime / Double(copies.count)
        for (index, copy) in copies.enumerated() {
            fade(copy, to: 1, after: Double(index) * step, during: step)
        }
    }

    /// Covers everything with a blurred `picture` at once. `open` takes it away.
    func cover(with picture: CVPixelBuffer) {
        show(picture)
        for copy in copies {
            copy.removeAllAnimations()
            copy.opacity = 1
        }
    }

    /// Changes to `picture` and takes the blur away.
    func open(on picture: CVPixelBuffer) {
        let old = copies.map(\.contents)
        show(picture)
        for (copy, old) in zip(copies, old) {
            guard let old, let new = copy.contents else { continue }
            let change = CABasicAnimation(keyPath: "contents")
            (change.fromValue, change.toValue, change.duration) = (old, new, Self.changeTime)
            copy.add(change, forKey: "contents")
        }
        // The blur shrinks at an even speed, and each copy has half the blur of the one above it.
        var start = 0.0, left = Self.openingTime
        for (index, copy) in copies.enumerated().reversed() {
            let time = index == 0 ? left : left / 2
            fade(copy, to: 0, after: start, during: time)
            start += time
            left -= time
        }
    }

    private func show(_ picture: CVPixelBuffer) {
        let images = BlurredCopies.of(picture)
        for (index, copy) in copies.enumerated() { copy.contents = index < images.count ? images[index] : nil }
    }

    private func fade(_ copy: CALayer, to opacity: Float, after delay: Double, during time: Double) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = copy.presentation()?.opacity ?? copy.opacity
        fade.toValue = opacity
        fade.beginTime = copy.convertTime(CACurrentMediaTime(), from: nil) + delay
        fade.duration = time
        // Until it starts, the copy stays as it is now.
        fade.fillMode = .backwards
        copy.opacity = opacity
        copy.add(fade, forKey: "opacity")
    }
}
