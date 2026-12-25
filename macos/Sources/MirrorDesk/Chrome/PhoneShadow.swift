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

    /// `phone` is the picture, on the screen.
    func follow(_ phone: CGRect, corner: CGFloat) {
        let frame = phone.insetBy(dx: -Self.margin, dy: -Self.margin)
        guard frame != self.frame || shadow.shadowPath == nil || corner != lastCorner else { return }
        let resized = frame.size != self.frame.size || corner != lastCorner || shadow.shadowPath == nil
        lastCorner = corner
        setFrame(frame, display: false)
        guard resized else { return }
        let bounds = CGRect(origin: .zero, size: frame.size)
        let inside = bounds.insetBy(dx: Self.margin, dy: Self.margin)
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

    private var lastCorner: CGFloat = -1
}
