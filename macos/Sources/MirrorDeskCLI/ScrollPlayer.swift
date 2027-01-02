import AppKit
import MirrorRenderer

/// Gives a gesture to the view as macOS does: one scroll event after the other, on the main thread, through `scrollWheel`.
@MainActor
struct ScrollPlayer {
    let view: MirrorSurfaceView

    /// Returns when it began, and what was played, with the times on the Mac's clock at which the events really went in.
    func play(_ gesture: ScrollGesture) async throws -> (start: Double, played: ScrollGesture) {
        guard let window = view.window, let screen = NSScreen.screens.first else { throw CheckFailure("the view has no window") }
        // An event without a window says where on the screen it is, and the view takes that as a place in the window.
        let middle = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        let place = CGPoint(x: middle.x, y: screen.frame.height - middle.y)
        let start = CACurrentMediaTime() + 0.05
        var played = gesture.steps
        for index in played.indices {
            let due = start + played[index].time
            let wait = due - CACurrentMediaTime()
            if wait > 0 { try await Task.sleep(for: .seconds(wait), tolerance: .zero) }
            guard window.occlusionState.contains(.visible) else { throw CheckFailure("the window is covered, so the screen gives no beat. Leave it in front and run this again.") }
            view.scrollWheel(with: try Self.event(played[index], at: place, due))
            played[index].time = CACurrentMediaTime()
        }
        return (start, ScrollGesture(steps: played))
    }

    /// `time`: when the fingers moved, in seconds since the Mac started.
    nonisolated static func event(_ step: ScrollGesture.Step, at place: CGPoint, _ time: Double) throws -> NSEvent {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: 0, wheel3: 0) else {
            throw CheckFailure("macOS made no scroll event")
        }
        let phase: CGScrollPhase? = switch step.phase {
        case .began: .began
        case .changed: .changed
        case .ended: .ended
        case .cancelled: .cancelled
        case .rest: .mayBegin
        }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase?.rawValue ?? 0))
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: step.dy)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: step.dx)
        event.location = place
        event.timestamp = CGEventTimestamp(max(0, time) * 1e9)
        guard let made = NSEvent(cgEvent: event) else { throw CheckFailure("AppKit refused a scroll event") }
        return made
    }
}
