import CoreGraphics
import MirrorLink

/// How a picture's size on the Mac becomes the size and the density of the phone's virtual display.
///
/// A dragged edge keeps `zoom`, so the display gets more or fewer dp (Android's unit of length), and
/// apps choose their layout by it: the phone's below 600 dp of width, the tablet's from 600, the
/// widest from 840. Cmd-plus and Cmd-minus change `zoom` with the window: the same layout, larger or
/// smaller.
struct DisplayScale: Equatable {
    /// A desk or an app. 1.5 pixels for each point cost less to encode than a Retina screen's 2.
    static let window = DisplayScale(pixelsPerPoint: MirrorMode.deskPixelsPerPoint)
    /// A phone is small, so a Retina screen's sharpness costs little.
    static let phone = DisplayScale(pixelsPerPoint: 2)
    /// Until the phone has told its own. Most phones are within 30 dp of it.
    static let usualPhone = CGSize(width: 412, height: 892)
    /// Outside of this, text is too small to read or a phone layout fills the screen.
    static let zooms: ClosedRange<CGFloat> = 0.5...2.5

    let pixelsPerPoint: CGFloat
    /// The density of the phone's own screen, once it is known. The display then has the same one: some apps
    /// say that they adapt to another density and do not, and would keep the wrong size when they move.
    var phoneDpi: CGFloat?
    /// Points on the Mac for each dp. At 1, Android's text is as large as the Mac's.
    var zoom: CGFloat = 1

    init(pixelsPerPoint: CGFloat) { self.pixelsPerPoint = pixelsPerPoint }

    /// The display for a picture of `points`. A large one gets fewer pixels, and a lower density with them.
    func display(for points: CGSize) -> ResizeDisplay {
        if let phoneDpi { return display(for: points, dpi: phoneDpi) }
        let perPoint = min(pixelsPerPoint, CGFloat(MirrorMode.deskMaxSide) / max(points.width, points.height, 1))
        // The encoder wants even sizes.
        func even(_ length: CGFloat) -> UInt16 { UInt16(max(320, Int(length * perPoint) & ~1)) }
        // From the even width, so that the width in dp stays the same at every zoom.
        let (width, dp) = (even(points.width), points.width / zoom)
        let dpi = dp > 0 ? (CGFloat(width) * 160 / dp).rounded() : 160 * perPoint
        // The phone refuses a density outside of 72 to 1000.
        return ResizeDisplay(width: width, height: even(points.height), dpi: UInt16(dpi.clamped(to: 72...1000)))
    }

    private func display(for points: CGSize, dpi: CGFloat) -> ResizeDisplay {
        let longest = max(points.width, points.height) / zoom
        let dpi = min(dpi, longest > 0 ? CGFloat(MirrorMode.deskMaxSide) * 160 / longest : dpi).rounded(.down).clamped(to: 72...1000)
        func even(_ length: CGFloat) -> UInt16 { UInt16(max(320, Int((length / zoom * dpi / 320).rounded()) * 2)) }
        return ResizeDisplay(width: even(points.width), height: even(points.height), dpi: UInt16(dpi))
    }

    /// How a phone of `dp` first shows: in 85% of the screen, but not larger than its text needs.
    static func phonePicture(_ dp: CGSize, on screen: CGSize) -> CGSize {
        let fit = ChromeLayout.fit(dp, in: CGSize(width: screen.width * 0.85, height: screen.height * 0.85))
        return fit.width > dp.width ? dp : fit
    }
}
