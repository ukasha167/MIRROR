import AppKit

/// A round progress bar. It takes no clicks: what lies under it does.
final class ProgressRing: NSView {
    /// So that a start is seen too.
    private static let least = 0.03
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private let line: CGFloat
    private let color: NSColor

    /// 0 to 1.
    var fraction = 0.0 { didSet { if fraction != oldValue { arc.strokeEnd = max(fraction, Self.least) } } }
    /// The phone is out of reach.
    var waits = false { didSet { if waits != oldValue { arc.opacity = waits ? 0.45 : 1 } } }

    init(side: CGFloat, line: CGFloat, color: NSColor) {
        (self.line, self.color) = (line, color)
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        wantsLayer = true
        let middle = CGPoint(x: side / 2, y: side / 2)
        // From the top, clockwise.
        let path = CGMutablePath()
        path.addArc(center: middle, radius: (side - line) / 2, startAngle: .pi / 2, endAngle: -.pi * 3 / 2, clockwise: true)
        for part in [track, arc] {
            part.path = path
            part.fillColor = nil
            part.lineWidth = line
            part.lineCap = .round
            layer?.addSublayer(part)
        }
        arc.strokeEnd = Self.least
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: side), heightAnchor.constraint(equalToConstant: side)])
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        track.strokeColor = color.withAlphaComponent(0.25).cgColor
        arc.strokeColor = color.cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
