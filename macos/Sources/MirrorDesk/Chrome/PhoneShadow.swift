import AppKit
import SwiftUI

/// The shadow of a phone window, in a window of its own right behind it. In the phone's window, macOS would
/// work out the shadow again for each video frame, and its clear edge would take clicks that belong to what
/// is behind. This one has a fixed path and lets every click through.
final class PhoneShadow: NSWindow {
    private static let margin: CGFloat = 48
    private let shadow = CALayer()
    /// Leaves out the phone itself, so that glass shows the desktop and not the shadow's middle.
    private let hole = CAShapeLayer()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isExcludedFromWindowsMenu = true
        collectionBehavior = [.ignoresCycle, .fullScreenNone]
        setAccessibilityElement(false)
        shadow.shadowColor = .black
        shadow.shadowOpacity = 0.32
        shadow.shadowRadius = 16
        shadow.shadowOffset = CGSize(width: 0, height: -6)
        hole.fillRule = .evenOdd
        shadow.mask = hole
        let view = NSView()
        view.wantsLayer = true
        view.layer?.addSublayer(shadow)
        contentView = view
    }

    /// macOS moves a window down that would reach under the menu bar. This one does when the phone is close to it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// `phone` is the picture on the screen, with the drawer beside it. `room`: how much wider it may become soon. This
    /// window has space for that from the start, so that only a path changes while the drawer moves.
    func follow(_ phone: CGRect, corner: CGFloat, room: CGFloat = 0) {
        let space = CGRect(x: phone.minX, y: phone.minY, width: phone.width + max(0, room), height: phone.height)
        let frame = space.insetBy(dx: -Self.margin, dy: -Self.margin)
        guard frame != self.frame || shadow.shadowPath == nil || corner != lastCorner || phone.width != lastWidth else { return }
        let resized = frame.size != self.frame.size || corner != lastCorner || phone.width != lastWidth || shadow.shadowPath == nil
        (lastCorner, lastWidth) = (corner, phone.width)
        if frame != self.frame { setFrame(frame, display: false) }
        guard resized else { return }
        let bounds = CGRect(origin: .zero, size: frame.size)
        let inside = CGRect(x: Self.margin, y: Self.margin, width: phone.width, height: phone.height)
        let radius = min(corner, inside.width / 2, inside.height / 2)
        // The same curve as the picture's layer has.
        let path = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: inside).cgPath
        let around = CGMutablePath()
        around.addRect(bounds)
        around.addPath(path)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shadow.frame = bounds
        shadow.shadowPath = path
        hole.path = around
        CATransaction.commit()
    }

    /// The phone came up, or went back. Darker, softer and further below.
    func lift(_ isUp: Bool) {
        let new: [(String, Any)] = [
            ("shadowOpacity", isUp ? 0.44 : 0.32), ("shadowRadius", isUp ? 20 : 16), ("shadowOffset", CGSize(width: 0, height: isUp ? -10 : -6)),
        ]
        for (key, value) in new {
            let change = CABasicAnimation(keyPath: key)
            (change.fromValue, change.toValue, change.duration) = ((shadow.presentation() ?? shadow).value(forKey: key), value, 0.25)
            change.timingFunction = CAMediaTimingFunction(name: .easeOut)
            shadow.setValue(value, forKey: key)
            shadow.add(change, forKey: key)
        }
    }

    private var lastCorner: CGFloat = -1, lastWidth: CGFloat = -1
}
