import CoreGraphics

/// Where the parts of a phone window go, and which sizes keep the picture's shape. y grows upwards.
///
///     strip    clear, `bar` + `gap` high: the toolbar slides out here
///     picture  the rest, with round corners
///
/// The strip always belongs to the window, so the picture stays in its place when the toolbar comes.
/// Clicks on the empty strip go to whatever is behind the window.
struct ChromeLayout: Equatable {
    static let bar: CGFloat = 44
    static let gap: CGFloat = 8
    static let strip = bar + gap
    /// The Mac does not know the phone's own corner radius: nothing in the link protocol tells it.
    /// Until it does, every window uses this one. It is not smaller than the radius that macOS
    /// gives a window, which would cut the edge line.
    static let corner: CGFloat = 26
    static let edge: CGFloat = 1
    /// The pointer shows the toolbar from this far below the top of the picture.
    static let nearTop: CGFloat = 28
    /// In full screen the toolbar covers the picture, so the pointer has to go to the very top.
    static let nearTopFullScreen: CGFloat = 4
    /// Room for the window buttons and four more.
    static let minWidth: CGFloat = 240
    private static let widthFullScreen: CGFloat = 420

    let picture: CGRect
    let toolbar: CGRect
    /// The toolbar stays while the pointer is in here.
    let hover: CGRect
    let corner: CGFloat

    init(bounds: CGRect, isFullScreen: Bool, isShown: Bool) {
        guard isFullScreen else {
            picture = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - Self.strip))
            toolbar = CGRect(x: 0, y: picture.maxY + Self.gap, width: bounds.width, height: Self.bar)
            hover = CGRect(x: 0, y: picture.maxY - Self.nearTop, width: bounds.width, height: Self.nearTop + Self.strip)
            corner = Self.corner
            return
        }
        let width = min(bounds.width, Self.widthFullScreen)
        picture = bounds
        toolbar = CGRect(x: ((bounds.width - width) / 2).rounded(), y: bounds.maxY - Self.strip, width: width, height: Self.bar)
        let height = isShown ? Self.strip + Self.nearTop : Self.nearTopFullScreen
        hover = CGRect(x: 0, y: bounds.maxY - height, width: bounds.width, height: height)
        corner = 0
    }

    // MARK: - Sizes

    static func window(for picture: CGSize) -> CGSize { CGSize(width: picture.width, height: picture.height + strip) }
    static func picture(in window: CGSize) -> CGSize { CGSize(width: window.width, height: max(0, window.height - strip)) }

    /// The largest size of this shape inside `space`.
    static func fit(_ shape: CGSize, in space: CGSize) -> CGSize {
        guard shape.width > 0, shape.height > 0 else { return space }
        let scale = min(space.width / shape.width, space.height / shape.height)
        return CGSize(width: (shape.width * scale).rounded(), height: (shape.height * scale).rounded())
    }

    /// The window size for a drag from `start` to `wanted` whose picture has this shape. An edge sets
    /// its own side and the other one follows. At a corner the larger picture wins.
    static func drag(from start: CGSize, to wanted: CGSize, shape: CGSize) -> CGSize {
        guard shape.width > 0, shape.height > 0 else { return wanted }
        let byHeight = (picture(in: wanted).height * shape.width / shape.height).rounded()
        let width = if wanted.width == start.width { byHeight }
            else if wanted.height == start.height { wanted.width }
            else { max(wanted.width, byHeight) }
        let clamped = max(minWidth, width)
        return window(for: CGSize(width: clamped, height: (clamped * shape.height / shape.width).rounded()))
    }

    /// The picture `factor` times as large, but not too large for the screen and not below `least`.
    static func scaled(_ picture: CGSize, by factor: CGFloat, least: CGSize, screen: CGSize) -> CGSize {
        guard picture.width > 0, picture.height > 0 else { return picture }
        let room = self.picture(in: screen)
        let most = max(1, min(room.width / picture.width, room.height / picture.height))
        let smallest = min(1, max(least.width / picture.width, least.height / picture.height))
        let scale = min(most, max(smallest, factor))
        return CGSize(width: (picture.width * scale).rounded(), height: (picture.height * scale).rounded())
    }

    /// A window of this size around the centre of the old one, moved so that it is on the screen.
    static func place(_ size: CGSize, around old: CGRect, on screen: CGRect) -> CGRect {
        func inside(_ wanted: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            max(low, min(wanted, high - length)).rounded()
        }
        return CGRect(x: inside(old.midX - size.width / 2, size.width, screen.minX, screen.maxX),
                      y: inside(old.midY - size.height / 2, size.height, screen.minY, screen.maxY),
                      width: size.width, height: size.height)
    }
}
