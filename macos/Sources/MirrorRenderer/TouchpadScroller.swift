import CoreGraphics
import MirrorLink

/// Turns the Mac's scroll with two fingers into the steps of a `TouchpadScroll`.
///
/// The phone drags one finger with them, which may leave the display, so there is no edge to run into. The finger
/// touches with the first movement, so resting fingers are no tap. Android flings with the speed it reads from the times.
struct TouchpadScroller: Sendable {
    /// A step without its place on the display.
    struct Step: Equatable {
        var action: TouchpadAction
        var delta = CGVector.zero
    }

    private var lane: ScrollLane?
    /// The last scroll ended with the fingers going up, so a list may still move.
    private var mayFling = false

    /// `delta` in phone pixels.
    mutating func handle(_ phase: TrackpadScrollTranslator.Phase, by delta: CGVector) -> [Step] {
        switch phase {
        // A mouse wheel, and macOS's own momentum: Android flings by itself.
        case .none, .momentum: return []
        case .rest:
            guard mayFling, lane == nil else { return [] }
            mayFling = false
            return [Step(action: .stop)]
        case .began:
            lane = ScrollLane()
            mayFling = false
            return [Step(action: .begin)] + move(delta)
        case .changed:
            // The scroll began outside the picture.
            return lane == nil ? handle(.began, by: delta) : move(delta)
        case .ended, .cancelled:
            guard lane != nil else { return [] }
            lane = nil
            mayFling = phase == .ended
            return [Step(action: phase == .ended ? .end : .stop)]
        }
    }

    private mutating func move(_ delta: CGVector) -> [Step] {
        guard delta != .zero, let step = lane?.step(delta), step != .zero else { return [] }
        return [Step(action: .move, delta: step)]
    }

    /// Phone pixels that an app ignores before it scrolls: Android's 8 dp, and one more to pass it.
    static func slop(_ density: CGFloat) -> CGFloat { density / 20 + 1 }

    /// 1/256 of a pixel, two's complement.
    static func fixed(_ pixels: CGFloat) -> UInt32 {
        UInt32(bitPattern: Int32(clamping: Int((max(-1e6, min(1e6, pixels)) * 256).rounded())))
    }
}
