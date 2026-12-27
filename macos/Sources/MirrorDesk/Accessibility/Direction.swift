import AppKit

/// Right-to-left languages, for the views that place their parts by themselves. Auto Layout and SwiftUI turn by themselves.
/// Home's icons and the status bar do not turn: they show the phone, which has a language of its own.
extension NSView {
    var isRightToLeft: Bool { userInterfaceLayoutDirection == .rightToLeft }

    /// `rect` as it is in a left-to-right language, and in the same place from the other end in the others.
    func turned(_ rect: CGRect, in width: CGFloat? = nil) -> CGRect {
        guard isRightToLeft else { return rect }
        return CGRect(x: (width ?? bounds.width) - rect.maxX, y: rect.minY, width: rect.width, height: rect.height)
    }
}
