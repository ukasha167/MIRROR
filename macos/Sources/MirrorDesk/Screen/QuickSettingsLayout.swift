import CoreGraphics

/// The measures of Control Centre in iOS 27, in points of an iPhone that is 402 pt wide: four columns of 70 pt with 15 pt
/// between them. A phone's window shows them at its own scale. A larger one keeps their size: in the middle at the top, or
/// from `wideFrom` on in the upper right corner, as on an iPad.
struct QuickSettingsLayout: Equatable {
    static let wideFrom: CGFloat = 600
    private static let phone: CGFloat = 402
    private static let status: CGFloat = 46
    let isWide: Bool
    /// For each point of the iPhone.
    let scale: CGFloat
    let margin: CGFloat
    /// The line with the battery. The grid follows under it.
    let top: CGFloat

    var cell: CGFloat { 70 * scale }
    var gap: CGFloat { 15 * scale }
    var statusHeight: CGFloat { Self.status * scale }
    var side: CGFloat { cell * 4 + gap * 3 }
    /// Two cells and the gap between them.
    var double: CGFloat { cell * 2 + gap }
    /// Of the square pieces.
    var corner: CGFloat { 36 * scale }

    init(_ size: CGSize, topInset: CGFloat) {
        isWide = size.width >= Self.wideFrom
        let wide = min(1, size.width / Self.phone)
        top = topInset + (isWide ? 4 : 18 * wide)
        // A window on its side may be too low.
        let high = (size.height - top - 16) / (Self.status + 70 * 4 + 15 * 3)
        scale = max(0.45, min(wide, high))
        margin = isWide ? 28 : (size.width - (70 * 4 + 15 * 3) * scale) / 2
    }
}
