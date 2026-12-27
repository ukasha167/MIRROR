import CoreGraphics
import MirrorLink

/// The strips at the top and the bottom of the picture for the Mac's status bar and the bar that goes Home. In dp, as
/// Android counts. Apps leave only the top free. The bar floats over them, as on an iPhone: with space for it, many apps
/// draw a grey strip there.
struct PhoneBars: Equatable {
    var top = IPhoneShape.statusBar
    var bottom = IPhoneShape.homeBar

    private static let highest: CGFloat = 80

    /// A phone with a large camera in its screen may need a higher status bar, which ends where Android's space
    /// for the camera does.
    init(hole: PhoneLook.Hole? = nil) {
        if let hole { top = min(Self.highest, max(top, (hole.y + hole.height).rounded())) }
    }

    func request(dpi: Int) -> ReserveBars {
        func pixels(_ dp: CGFloat) -> UInt16 { UInt16(clamping: Int((dp * CGFloat(dpi) / 160).rounded())) }
        return ReserveBars(top: pixels(top), bottom: 0)
    }
}
