import CoreGraphics
import MirrorLink
import MirrorRenderer

/// Turns the window's swipe back into the steps that the app on the phone follows.
struct BackSteps {
    /// In points.
    let view: CGSize
    /// The phone's display in pixels, and its dots per inch.
    let display: CGSize
    let density: CGFloat

    private var last: BackGesture?

    init(view: CGSize, display: CGSize, density: CGFloat) {
        (self.view, self.display, self.density) = (view, display, density)
    }

    /// `distance` and `y` in points.
    mutating func moved(fromLeft: Bool, distance: CGFloat, y: CGFloat, goesBack: Bool) -> BackGesture {
        let across = max(0, distance) * display.width / max(1, view.width)
        let dp = max(1, density) / 160
        let progress = Self.progress(across / dp, of: display.width / dp)
        let step = BackGesture(
            action: last == nil ? .begin : .move, fromLeft: fromLeft,
            x: UInt16(clamping: Int(fromLeft ? across : max(0, display.width - across))),
            y: UInt16(clamping: Int(max(0, y) * display.height / max(1, view.height))),
            progress: UInt16(clamping: Int((progress * CGFloat(UInt16.max)).rounded())), goesBack: goesBack)
        last = step
        return step
    }

    /// Nil when it never moved.
    func ended(goesBack: Bool) -> BackGesture? {
        guard var step = last else { return nil }
        (step.action, step.goesBack) = (goesBack ? .end : .stop, goesBack)
        return step
    }

    /// From 0 to 1, as Android counts it (`BackTouchTracker`), in dp. On a wide display the first 412 dp count for
    /// more, or the app would hardly move.
    static func progress(_ distance: CGFloat, of width: CGFloat) -> CGFloat {
        let linear: CGFloat = 412, slope: CGFloat = 0.2
        guard distance > 0, width > 0 else { return 0 }
        guard width > linear else { return min(1, distance / width) }
        let rest = width - linear, first = linear + rest * slope
        let part = min(1, max(0, distance - linear) / rest)
        return min(1, distance / (first + (width - first) * part))
    }
}
