import AppKit
import MirrorLink

/// Two fingers on the trackpad: scroll, pinch and rotate. And the mouse wheel.
extension MirrorSurfaceView {
    public override func scrollWheel(with event: NSEvent) {
        if edgeScrolled(event) { return }
        scroll(Self.phase(of: event), at: event.locationInWindow, by: CGVector(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY),
               time: event.timestamp)
    }

    /// `location` in the window, `delta` in points or, for a mouse wheel, in lines. `time` in seconds since the Mac started.
    package func scroll(_ phase: TrackpadScrollTranslator.Phase, at location: CGPoint, by delta: CGVector, time: TimeInterval) {
        guard let (x, y, w, h) = mappedPosition(location) else { return }
        let fit = videoRect
        // Points to phone pixels, so content moves under the fingers at the same speed.
        let scale = fit.width > 0 ? CGFloat(w) / fit.width : 1
        let pixels = CGVector(dx: delta.dx * scale, dy: delta.dy * scale)
        let outputs = scroll.handle(phase: phase, location: CGPoint(x: CGFloat(x), y: CGFloat(y)), delta: pixels, wheelDelta: delta)
        let messages = outputs.map { Self.message($0, w, h) }
        guard let onScroll, phase != .none else {
            messages.forEach { onControl?($0) }
            return
        }
        var moves = touchpad.handle(phase, by: pixels)
        // The two may decide on an axis at different steps. An older helper must not miss the finger then.
        if moves.isEmpty, !messages.isEmpty { moves = [.init(action: .move)] }
        let steps = moves.map { step in
            TouchpadScroll(action: step.action, x: UInt16(clamping: x), y: UInt16(clamping: y), width: w, height: h,
                           dx: TouchpadScroller.fixed(step.delta.dx), dy: TouchpadScroller.fixed(step.delta.dy),
                           timeMs: UInt64(max(0, time) * 1000))
        }
        for (index, step) in steps.enumerated() { onScroll(step, index == steps.count - 1 ? messages : []) }
    }

    private static func message(_ output: TrackpadScrollTranslator.Output, _ w: UInt16, _ h: UInt16) -> Data {
        switch output {
        case .touch(let action, let p):
            ScrcpyControlEncoder.injectTouch(
                action: action, pointerId: TrackpadScrollTranslator.fingerPointerId,
                x: Int32(p.x.rounded()), y: Int32(p.y.rounded()), screenWidth: w, screenHeight: h,
                pressure: action == .up ? 0 : 1, actionButton: 0, buttons: 0)
        case .wheel(let dx, let dy, let p):
            ScrcpyControlEncoder.injectScroll(
                x: Int32(p.x), y: Int32(p.y), screenWidth: w, screenHeight: h, horizontalScroll: dx, verticalScroll: dy)
        }
    }

    public override func magnify(with event: NSEvent) { move(.pinch, by: event.magnification, event) }

    public override func rotate(with event: NSEvent) { move(.rotation, by: CGFloat(event.rotation), event) }

    private func move(_ gesture: TwoFingers.Gesture, by amount: CGFloat, _ event: NSEvent) {
        let phase: TwoFingers.Phase
        if event.phase.contains(.began) { phase = .began }
        else if event.phase.contains(.ended) || event.phase.contains(.cancelled) { phase = .ended }
        else { phase = .changed }
        move(gesture, phase, at: event.locationInWindow, by: amount)
    }

    /// `location` in the window.
    package func move(_ gesture: TwoFingers.Gesture, _ phase: TwoFingers.Phase, at location: CGPoint, by amount: CGFloat) {
        guard let (x, y, w, h) = mappedPosition(location) else { return }
        if let density = density?() { twoFingers.density = CGFloat(density) }
        for finger in twoFingers.handle(gesture, phase, location: CGPoint(x: CGFloat(x), y: CGFloat(y)), amount: amount) {
            onControl?(ScrcpyControlEncoder.injectTouch(
                action: finger.action, pointerId: finger.pointerId,
                x: Int32(finger.point.x.rounded()), y: Int32(finger.point.y.rounded()),
                screenWidth: w, screenHeight: h,
                pressure: finger.action == .up ? 0 : 1, actionButton: 0, buttons: 0))
        }
    }

    static func phase(of event: NSEvent) -> TrackpadScrollTranslator.Phase {
        if !event.momentumPhase.isEmpty { return .momentum }
        let p = event.phase
        if p.contains(.mayBegin) { return .rest }
        if p.contains(.began) { return .began }
        if p.contains(.changed) { return .changed }
        if p.contains(.ended) { return .ended }
        if p.contains(.cancelled) { return .cancelled }
        return .none
    }
}
