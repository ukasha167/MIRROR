import CoreGraphics

/// Four columns and four rows of square cells. In a phone's window the grid takes the width, as on an iPhone. In a wide
/// window it sits in the upper right corner with cells of one size, as on an iPad and a Mac.
struct QuickSettingsLayout: Equatable {
    static let wideFrom: CGFloat = 600
    let isWide: Bool
    let cell: CGFloat
    let gap: CGFloat
    let margin: CGFloat
    let top: CGFloat

    var side: CGFloat { cell * 4 + gap * 3 }
    /// Two cells and the gap between them.
    var double: CGFloat { cell * 2 + gap }

    init(_ size: CGSize, topInset: CGFloat) {
        isWide = size.width >= Self.wideFrom
        gap = isWide ? 14 : max(8, (size.width * 0.036).rounded())
        margin = isWide ? 18 : max(12, (size.width * 0.068).rounded())
        top = topInset + (isWide ? 14 : max(10, (size.height * 0.05).rounded()))
        let wide = isWide ? 72 : (size.width - margin * 2 - gap * 3) / 4
        let high = (size.height - top - margin - gap * 3) / 4
        cell = max(36, min(wide, high, 92).rounded(.down))
    }
}
