import AppKit
import SwiftUI

/// Sides of the window that a hand pulls. x: -1 left, 1 right. y: -1 bottom, 1 top.
struct ResizeSides: Equatable {
    var x = 0, y = 0

    /// How far the band goes into the picture, and out of it.
    static let inside: CGFloat = 3, outside: CGFloat = 8

    init(x: Int = 0, y: Int = 0) { (self.x, self.y) = (x, y) }

    /// Nil away from the picture's edge, and at its top, where the toolbar is.
    init?(at point: CGPoint, picture: CGRect, corner: CGFloat) {
        let corner = min(corner, picture.width / 2, picture.height / 2)
        let to = CGPoint(x: abs(point.x - picture.midX) - picture.width / 2 + corner, y: abs(point.y - picture.midY) - picture.height / 2 + corner)
        let gap = hypot(max(to.x, 0), max(to.y, 0)) + min(max(to.x, to.y), 0) - corner
        guard gap >= -Self.inside, gap <= Self.outside else { return nil }
        let (side, end) = (point.x < picture.midX ? -1 : 1, point.y < picture.midY ? -1 : 1)
        // On a round corner the middle of the curve pulls both ways.
        let isCorner = to.x > 0 && to.y > 0 && (0.4...2.5).contains(to.y / to.x)
        if isCorner { (x, y) = (side, end) } else if to.x > to.y { x = side } else { y = end }
        if self == ResizeSides(y: 1) { return nil }
    }

    /// The window's frame after a pull of `distance` from `start`. `allowed` keeps the shape and the least size.
    func frame(from start: CGRect, by distance: CGVector, allowed: (CGSize) -> CGSize) -> CGRect {
        let size = allowed(CGSize(width: start.width + CGFloat(x) * distance.dx, height: start.height + CGFloat(y) * distance.dy))
        return CGRect(x: x < 0 ? start.maxX - size.width : start.minX, y: y > 0 ? start.minY : start.maxY - size.height, width: size.width, height: size.height)
    }

    @MainActor var cursor: NSCursor {
        let position: NSCursor.FrameResizePosition = switch (x, y) {
        case (-1, 0): .left
        case (1, 0): .right
        case (0, -1): .bottom
        case (-1, 1): .topLeft
        case (1, 1): .topRight
        case (-1, _): .bottomLeft
        case (1, _): .bottomRight
        default: .top
        }
        return .frameResize(position: position, directions: .all)
    }
}

/// Resizes the window at the phone's own edge. macOS does it at the edge of the window, which is some points outside of
/// the phone, and at a round corner far from it.
final class ResizeRing: NSView {
    private var picture = CGRect.zero, corner: CGFloat = 0
    /// Nearly clear: macOS gives clicks on clear parts of a window to what is behind it.
    private let band = CAShapeLayer()
    private var pull: (sides: ResizeSides, frame: CGRect, start: CGPoint)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        band.fillColor = CGColor(gray: 0, alpha: 0.012)
        band.fillRule = .evenOdd
        band.actions = ["path": NSNull(), "position": NSNull(), "bounds": NSNull()]
        layer?.addSublayer(band)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func follow(_ picture: CGRect, corner: CGFloat) {
        guard picture != self.picture || corner != self.corner else { return }
        (self.picture, self.corner) = (picture, corner)
        func outline(_ rect: CGRect, _ radius: CGFloat) -> CGPath { RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath }
        let out = ResizeSides.outside, path = CGMutablePath()
        path.addPath(outline(picture.insetBy(dx: -out, dy: -out), corner + out))
        path.addPath(outline(picture, corner))
        band.path = path
        window?.invalidateCursorRects(for: self)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview else { return nil }
        return ResizeSides(at: convert(point, from: superview), picture: picture, corner: corner) == nil ? nil : self
    }

    /// Rows and columns of small squares along the edge. They cost nothing while the pointer moves.
    override func resetCursorRects() {
        guard picture.width > 2 * corner, picture.height > 2 * corner else { return }
        let (low, high) = (ResizeSides.inside, ResizeSides.outside), wide = low + high
        let tall = picture.height - 2 * corner
        addCursorRect(CGRect(x: picture.minX - high, y: picture.minY + corner, width: wide, height: tall), cursor: ResizeSides(x: -1).cursor)
        addCursorRect(CGRect(x: picture.maxX - low, y: picture.minY + corner, width: wide, height: tall), cursor: ResizeSides(x: 1).cursor)
        addCursorRect(CGRect(x: picture.minX + corner, y: picture.minY - high, width: picture.width - 2 * corner, height: wide), cursor: ResizeSides(y: -1).cursor)
        let steps = max(4, Int(corner / 5)), side: CGFloat = 8
        for (x, y) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(CGFloat, CGFloat)] {
            let middle = CGPoint(x: x < 0 ? picture.minX + corner : picture.maxX - corner, y: y < 0 ? picture.minY + corner : picture.maxY - corner)
            for step in 0...steps {
                let angle = CGFloat(step) / CGFloat(steps) * .pi / 2, away = corner + (high - low) / 2
                let point = CGPoint(x: middle.x + x * cos(angle) * away, y: middle.y + y * sin(angle) * away)
                guard let sides = ResizeSides(at: point, picture: picture, corner: corner) else { continue }
                addCursorRect(CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side), cursor: sides.cursor)
            }
        }
    }

    // MARK: - The pull

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func onScreen(_ event: NSEvent) -> CGPoint { window?.convertPoint(toScreen: event.locationInWindow) ?? .zero }

    override func mouseDown(with event: NSEvent) {
        guard let window, let sides = ResizeSides(at: convert(event.locationInWindow, from: nil), picture: picture, corner: corner) else { return }
        pull = (sides, window.frame, onScreen(event))
        window.delegate?.windowWillStartLiveResize?(Notification(name: NSWindow.willStartLiveResizeNotification, object: window))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let pull else { return }
        let now = onScreen(event), least = window.contentMinSize
        let frame = pull.sides.frame(from: pull.frame, by: CGVector(dx: now.x - pull.start.x, dy: now.y - pull.start.y)) { wanted in
            let size = CGSize(width: max(least.width, wanted.width), height: max(least.height, wanted.height))
            return window.delegate?.windowWillResize?(window, to: size) ?? size
        }
        if frame != window.frame { window.setFrame(frame, display: true) }
        pull.sides.cursor.set()
    }

    override func mouseUp(with event: NSEvent) {
        guard let window, pull != nil else { return }
        pull = nil
        window.delegate?.windowDidEndLiveResize?(Notification(name: NSWindow.didEndLiveResizeNotification, object: window))
    }
}
