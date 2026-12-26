import AppKit

/// A soft shade at the top edge of the picture that keeps the status bar readable.
final class ShadeView: NSView {
    /// Light under dark letters, dark under light ones.
    var isLight = false { didSet { if isLight != oldValue { colour() } } }
    private let gradient = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = gradient
        wantsLayer = true
        // AppKit's layers have their start at the bottom.
        (gradient.startPoint, gradient.endPoint) = (CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0))
        gradient.locations = [0, 0.6, 1]
        colour()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func colour() {
        let grey: CGFloat = isLight ? 1 : 0
        gradient.colors = [0.55, 0.35, 0].map { CGColor(gray: grey, alpha: $0) }
    }
}
