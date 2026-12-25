import CoreGraphics
import MirrorLink

/// The space at the top and the bottom of the picture that belongs to the Mac's status bar and the bar
/// that goes Home. In dp, as Android counts.
struct PhoneBars: Equatable {
    var top: CGFloat = 28
    var bottom: CGFloat = 24

    /// Between the camera and the end of the status bar on a Pixel.
    private static let underHole: CGFloat = 4
    private static let highest: CGFloat = 80

    /// A phone with a camera in its screen has a higher status bar.
    init(hole: PhoneLook.Hole? = nil) {
        if let hole { top = min(Self.highest, max(top, (hole.y + hole.height + Self.underHole).rounded())) }
    }

    func request(dpi: Int) -> ReserveBars {
        func pixels(_ dp: CGFloat) -> UInt16 { UInt16(clamping: Int((dp * CGFloat(dpi) / 160).rounded())) }
        return ReserveBars(top: pixels(top), bottom: pixels(bottom))
    }
}
