import CoreGraphics

/// Android turns our display when an app wants the other way up, such as a game in landscape. No message tells
/// it: the pictures come with the sides of the asked size swapped.
struct DisplayTurn: Equatable {
    /// The window as it was before it turned with the app.
    struct Upright: Equatable {
        let frame: CGRect
        let zoom: CGFloat
        /// The frame that the turn gave it. Another one now: the user moved or resized the window since.
        let turned: CGRect
    }

    /// The encoder rounds a size to a multiple of up to this.
    private static let rounding: CGFloat = 16

    /// The display's size as the Mac asked for it, or as Android turned it since. In pixels.
    var asked = CGSize.zero
    /// Nil: the window stands as the user has it.
    var upright: Upright?
    /// The app is still on its way into the window, which turns when it is there.
    var waits = false

    /// True when the pictures have the sides of `asked` swapped. A size that is on its way from an earlier drag
    /// has neither shape, and a square shows no difference.
    func isTurned(_ size: CGSize) -> Bool { !Self.fits(size, asked) && Self.fits(size, asked.turned) }

    private static func fits(_ size: CGSize, _ other: CGSize) -> Bool {
        abs(size.width - other.width) < rounding && abs(size.height - other.height) < rounding
    }

    /// The picture on its side, no larger than `room`. `zoom` goes down with it, so the app keeps its size in dp.
    static func turn(_ picture: CGSize, zoom: CGFloat, in room: CGSize) -> (picture: CGSize, zoom: CGFloat) {
        let turned = picture.turned
        guard turned.width > room.width || turned.height > room.height, turned.width > 0 else { return (turned, zoom) }
        let fit = ChromeLayout.fit(turned, in: room)
        return (fit, zoom * fit.width / turned.width)
    }
}

extension CGSize {
    var turned: CGSize { CGSize(width: height, height: width) }
    var isWide: Bool { width > height }
}
