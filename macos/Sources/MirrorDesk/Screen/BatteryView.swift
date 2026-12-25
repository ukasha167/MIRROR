import AppKit

/// Android's battery: a pill that is full from the left, with the number in it when the phone shows one, and
/// green with a bolt while it charges.
final class BatteryView: NSView {
    struct Look: Equatable {
        /// 0 to 100. Nil: not known, and nothing is drawn.
        var charge: Int?
        var isCharging = false
        var showsNumber = false
        var isOnLight = false
        /// Points for each dp, with the size of text that the user chose on the phone.
        var scale: CGFloat = 1
    }

    var look = Look() {
        didSet {
            guard look != oldValue else { return }
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    // In dp at Android's own text size.
    private static let body = CGSize(width: 24, height: 13)
    private static let knob = CGSize(width: 1.5, height: 5)
    private static let bolt = CGSize(width: 8, height: 11)
    private static let lowCharge = 20

    override var intrinsicContentSize: NSSize {
        let end = look.isCharging ? Self.bolt.width / 2 : Self.knob.width + 1
        return NSSize(width: (Self.body.width + end) * look.scale, height: Self.body.height * look.scale)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let charge = look.charge else { return }
        let scale = look.scale
        let ink: NSColor = look.isOnLight ? .black : .white
        let body = CGRect(x: 0, y: (bounds.height - Self.body.height * scale) / 2, width: Self.body.width * scale, height: Self.body.height * scale)
        let shape = NSBezierPath(roundedRect: body, xRadius: 4 * scale, yRadius: 4 * scale)
        let full = look.isCharging ? NSColor(srgbRed: 0.1, green: 0.78, blue: 0.31, alpha: 1)
            : charge <= Self.lowCharge ? NSColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1) : ink
        ink.withAlphaComponent(0.4).setFill()
        shape.fill()
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        full.setFill()
        CGRect(x: body.minX, y: body.minY, width: body.width * CGFloat(charge) / 100, height: body.height).fill()
        NSGraphicsContext.restoreGraphicsState()
        if !look.isCharging {
            let knob = CGRect(x: body.maxX + scale, y: bounds.midY - Self.knob.height * scale / 2, width: Self.knob.width * scale, height: Self.knob.height * scale)
            ink.withAlphaComponent(charge == 100 ? 1 : 0.4).setFill()
            NSBezierPath(roundedRect: knob, xRadius: knob.width / 2, yRadius: knob.width / 2).fill()
        }
        if look.showsNumber { drawNumber(charge, in: body, on: full == ink ? ink : .white) }
        if look.isCharging { drawBolt(at: CGPoint(x: body.maxX, y: bounds.midY), ink) }
    }

    private func drawNumber(_ charge: Int, in body: CGRect, on back: NSColor) {
        let font = NSFont.systemFont(ofSize: 10 * look.scale, weight: .bold)
        let colour: NSColor = back == .black ? .white : NSColor(white: 0.05, alpha: 0.9)
        let text = NSAttributedString(string: String(charge), attributes: [.font: font, .foregroundColor: colour, .kern: -0.2 * look.scale])
        let size = text.size()
        let shift = look.isCharging ? 1.5 * look.scale : 0
        text.draw(at: CGPoint(x: body.midX - size.width / 2 - shift, y: body.midY - size.height / 2))
    }

    private func drawBolt(at middle: CGPoint, _ ink: NSColor) {
        let (w, h) = (Self.bolt.width * look.scale, Self.bolt.height * look.scale)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: middle.x + (x - 0.5) * w, y: middle.y + (y - 0.5) * h) }
        let bolt = NSBezierPath()
        bolt.move(to: point(0.62, 1))
        for (x, y) in [(0.0, 0.42), (0.42, 0.42), (0.36, 0.0), (1.0, 0.6), (0.56, 0.6)] { bolt.line(to: point(x, y)) }
        bolt.close()
        // A gap around it keeps it apart from the number.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.compositingOperation = .destinationOut
        bolt.lineWidth = 2 * look.scale
        bolt.lineJoinStyle = .round
        NSColor.black.setStroke()
        bolt.stroke()
        NSGraphicsContext.restoreGraphicsState()
        ink.setFill()
        bolt.fill()
    }
}
