import CoreGraphics

/// The clear part of a phone window around the picture. The toolbar shows there. It always belongs to the
/// window, so the picture stays in its place when the toolbar comes.
struct ChromeEdges: Equatable {
    var top, side, bottom: CGFloat
    /// Clear space at the right end of the window, into which the drawer of the recent files comes out.
    var drawer: CGFloat = 0

    /// The debug windows: a separate bar above the picture.
    static let pill = ChromeEdges(top: ChromeLayout.strip, side: 0, bottom: 0)
    /// The Dock app: one sheet of glass behind the whole phone. About 10% and 1.7% of a phone's usual width,
    /// as in iPhone Mirroring, but fixed: buttons do not shrink with the window.
    static let sheet = ChromeEdges(top: 36, side: 6, bottom: 6)

    var isSheet: Bool { side > 0 }

    func window(for picture: CGSize) -> CGSize {
        CGSize(width: picture.width + 2 * side + drawer, height: picture.height + top + bottom)
    }

    func picture(in window: CGSize) -> CGSize {
        CGSize(width: max(0, window.width - 2 * side - drawer), height: max(0, window.height - top - bottom))
    }
}

/// Where the parts of a phone window go, and which sizes keep the picture's shape. y grows upwards.
///
///     pill     clear, `bar` + `gap` high, then the picture. The toolbar slides out above the picture.
///     sheet    the picture inside the edges. The toolbar is the whole window, behind the picture.
///
/// Clicks on the empty edges go to whatever is behind the window, except on `ResizeRing`.
struct ChromeLayout: Equatable {
    static let bar: CGFloat = 44
    static let gap: CGFloat = 8
    static let strip = bar + gap
    /// For the debug windows, and until the phone has told its own. It is not smaller than the radius that
    /// macOS gives a window, which would cut the edge line. Inside a sheet's edges a smaller one is safe.
    static let corner: CGFloat = 26
    static let edge: CGFloat = 1
    /// What macOS gives a window with a title bar.
    static let windowCorner: CGFloat = 16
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

    /// `drawer`: how far it is out.
    init(bounds: CGRect, isFullScreen: Bool, isShown: Bool, edges: ChromeEdges = .pill, drawer: CGFloat = 0, corner: CGFloat = Self.corner) {
        guard isFullScreen else {
            picture = CGRect(origin: CGPoint(x: edges.side, y: edges.bottom), size: edges.picture(in: bounds.size))
            let width = bounds.width - edges.drawer + drawer
            toolbar = edges.isSheet ? CGRect(x: 0, y: 0, width: width, height: bounds.height) : CGRect(x: 0, y: picture.maxY + Self.gap, width: width, height: Self.bar)
            hover = CGRect(x: 0, y: picture.maxY - Self.nearTop, width: width, height: Self.nearTop + edges.top)
            self.corner = corner
            return
        }
        let width = min(bounds.width, Self.widthFullScreen)
        picture = bounds
        toolbar = CGRect(x: ((bounds.width - width) / 2).rounded(), y: bounds.maxY - Self.strip, width: width, height: Self.bar)
        let height = isShown ? Self.strip + Self.nearTop : Self.nearTopFullScreen
        hover = CGRect(x: 0, y: bounds.maxY - height, width: bounds.width, height: height)
        self.corner = 0
    }

    // MARK: - Sizes

    /// The largest size of this shape inside `space`.
    static func fit(_ shape: CGSize, in space: CGSize) -> CGSize {
        guard shape.width > 0, shape.height > 0 else { return space }
        let scale = min(space.width / shape.width, space.height / shape.height)
        return CGSize(width: (shape.width * scale).rounded(), height: (shape.height * scale).rounded())
    }

    /// The window size for a drag from `start` to `wanted` whose picture has this shape. An edge sets
    /// its own side and the other one follows. At a corner the larger picture wins.
    static func drag(from start: CGSize, to wanted: CGSize, shape: CGSize, edges: ChromeEdges = .pill) -> CGSize {
        guard shape.width > 0, shape.height > 0 else { return wanted }
        let byHeight = (edges.picture(in: wanted).height * shape.width / shape.height).rounded()
        let width = if wanted.width == start.width { byHeight }
            else if wanted.height == start.height { edges.picture(in: wanted).width }
            else { max(edges.picture(in: wanted).width, byHeight) }
        let clamped = max(minWidth, width)
        return edges.window(for: CGSize(width: clamped, height: (clamped * shape.height / shape.width).rounded()))
    }

    /// The picture `factor` times as large, but not too large for the screen and not below `least`.
    static func scaled(_ picture: CGSize, by factor: CGFloat, least: CGSize, screen: CGSize, edges: ChromeEdges = .pill) -> CGSize {
        guard picture.width > 0, picture.height > 0 else { return picture }
        let room = edges.picture(in: screen)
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
