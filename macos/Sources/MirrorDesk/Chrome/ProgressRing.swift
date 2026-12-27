import AppKit

/// A round progress bar with the percent as a number inside. It takes no clicks: what lies under it does.
final class ProgressRing: NSView {
    /// So that a start is seen too.
    private static let least = 0.03
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private let line: CGFloat
    private let color: NSColor
    private let number = NSTextField(labelWithString: "")

    /// 0 to 1.
    var fraction = 0.0 { didSet { if fraction != oldValue { arc.strokeEnd = max(fraction, Self.least) } } }
    /// 0 to 100, whole numbers only.
    var percent = 0 { didSet { if percent != oldValue { number.stringValue = String(percent) } } }
    /// The phone is out of reach.
    var waits = false {
        didSet {
            guard waits != oldValue else { return }
            arc.opacity = waits ? 0.45 : 1
            number.alphaValue = waits ? 0.45 : 1
        }
    }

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
        // Digits of one width, so that the number does not shake while it counts. "100" has to fit too.
        number.font = .monospacedDigitSystemFont(ofSize: ((side - 2 * line) * 0.46).rounded(), weight: .semibold)
        number.textColor = color
        number.stringValue = "0"
        number.setAccessibilityElement(false)
        number.translatesAutoresizingMaskIntoConstraints = false
        addSubview(number)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: side), heightAnchor.constraint(equalToConstant: side),
            number.centerXAnchor.constraint(equalTo: centerXAnchor), number.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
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
