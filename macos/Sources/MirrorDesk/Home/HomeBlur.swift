import AppKit
import MirrorRenderer
import QuartzCore

/// Blurs Home in place, as an iPhone does behind an app that opens. Mirror blurs its own drawing, so macOS's settings
/// change nothing, and the blur can follow a hand. Four copies lie over each other, each more blurred than the one
/// under it. Fading them in one after the other looks like one blur that grows.
@MainActor
final class HomeBlur {
    let layer = CALayer()
    private let copies: [CALayer]
    private let wall = CALayer(), shade = CALayer()
    /// The drawing of Home changed since the copies were made.
    var isStale = true
    /// Draws Home in half of its points, which is a quarter of a Retina screen's pixels.
    var draw: () -> CGImage? = { nil }

    /// How dark Home gets, as measured.
    private static let darkest: CGFloat = 0.34

    init() {
        copies = (0..<BlurredCopies.count).map { _ in CALayer() }
        for part in copies + [wall, shade] {
            part.opacity = 0
            part.contentsGravity = .resize
            layer.addSublayer(part)
        }
        for part in copies + [wall, shade, layer] {
            part.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            part.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "opacity": NSNull()]
        }
        wall.contentsGravity = .resizeAspectFill
        shade.backgroundColor = .black
    }

    /// The wallpaper alone, blurred, behind the app list.
    var wallpaper: CGImage? { didSet { wall.contents = wallpaper } }

    func refresh() {
        guard isStale, let picture = draw() else { return }
        let images = BlurredCopies.of(small: picture)
        guard !images.isEmpty else { return }
        for (index, copy) in copies.enumerated() { copy.contents = index < images.count ? images[index] : images.last }
        isStale = false
    }

    /// `amount`: of the blur. `list`: how much of the app list is there. Both 0 to 1.
    func show(_ amount: CGFloat, list: CGFloat, isDark: Bool = true) {
        if amount > 0 { refresh() }
        for (index, copy) in copies.enumerated() {
            copy.opacity = Float(min(max(amount * CGFloat(copies.count) - CGFloat(index), 0), 1))
        }
        wall.opacity = Float(min(max(list, 0), 1))
        shade.opacity = Float(max(isDark ? min(max(amount, 0), 1) * Self.darkest : 0, min(max(list, 0), 1) * 0.3))
    }
}
