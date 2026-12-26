import AppKit
import MirrorLink

/// Two fingers on the trackpad: scroll, pinch and rotate. And the mouse wheel.
extension MirrorSurfaceView {
    public override func scrollWheel(with event: NSEvent) {
        // Two fingers that click seldom keep still.
        if longPress != nil {
            heldScroll = nil
            return
        }
        if edgeScrolled(event) { return }
        scroll(Self.phase(of: event), at: event.locationInWindow, by: scrolling().content(event.hand, isNatural: event.isDirectionInvertedFromDevice),
               time: event.timestamp)
    }

    /// `location` in the window, `delta` in points or, for a mouse wheel, in lines. `time` in seconds since the Mac started.
    package func scroll(_ phase: TrackpadScrollTranslator.Phase, at location: CGPoint, by delta: CGVector, time: TimeInterval) {
        // The fingers pinch or turn. Android knows one gesture at a time.
        if twoFingers.isOpen, phase == .began || phase == .changed { return }
        if longPress != nil { return }
        if phase == .began {
            onInput()
            leaveHover()
        }
        guard let (x, y, w, h) = mappedPosition(location) else { return }
        let fit = videoRect
        // Points to phone pixels, so content moves under the fingers at the same speed.
        let scale = fit.width > 0 ? CGFloat(w) / fit.width : 1
        let pixels = CGVector(dx: delta.dx * scale, dy: delta.dy * scale)
        let outputs = scroll.handle(phase: phase, location: CGPoint(x: CGFloat(x), y: CGFloat(y)), delta: pixels, wheelDelta: delta)
        let messages = outputs.map { Self.message($0, w, h) }
        guard let onTrackpad, phase != .none else {
            messages.forEach { onControl?($0) }
            return
        }
        var moves = touchpad.handle(phase, by: pixels)
        // The two may decide on an axis at different steps. An older helper must not miss the finger then.
        if moves.isEmpty, !messages.isEmpty { moves = [.init(action: .move)] }
        let steps = moves.map { step in
            TouchpadScroll(action: step.action, x: UInt16(clamping: x), y: UInt16(clamping: y), width: w, height: h,
                           dx: TouchpadScroller.fixed(step.action == .begin ? TouchpadScroller.slop(phoneDensity) : step.delta.dx), dy: TouchpadScroller.fixed(step.delta.dy),
                           timeMs: Self.milliseconds(time))
        }
        for (index, step) in steps.enumerated() { onTrackpad(.scroll(step), index == steps.count - 1 ? messages : []) }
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
        move(gesture, phase, at: event.locationInWindow, by: amount, time: event.timestamp)
    }

    /// `location` in the window. `time` in seconds since the Mac started.
    package func move(_ gesture: TwoFingers.Gesture, _ phase: TwoFingers.Phase, at location: CGPoint, by amount: CGFloat,
                      time: TimeInterval) {
        guard let (x, y, w, h) = mappedPosition(location) else { return }
        if phase == .began {
            cancelLongPress()
            leaveHover()
        }
        if phase == .began, !twoFingers.isOpen { scroll(.cancelled, at: location, by: .zero, time: time) }
        twoFingers.density = phoneDensity
        let steps = twoFingers.handle(gesture, phase, location: CGPoint(x: CGFloat(x), y: CGFloat(y)), amount: amount)
        for step in steps {
            func whole(_ value: CGFloat) -> UInt16 { UInt16(clamping: Int(value.rounded())) }
            let action: ScrcpyControlEncoder.TouchAction = step.action == .begin ? .down : step.action == .move ? .move : .up
            let old = zip([TwoFingers.pointerIds.0, TwoFingers.pointerIds.1], [step.first, step.second]).map { id, point in
                ScrcpyControlEncoder.injectTouch(
                    action: action, pointerId: id, x: Int32(point.x.rounded()), y: Int32(point.y.rounded()),
                    screenWidth: w, screenHeight: h, pressure: action == .up ? 0 : 1, actionButton: 0, buttons: 0)
            }
            guard let onTrackpad else {
                old.forEach { onControl?($0) }
                continue
            }
            onTrackpad(.pair(TouchPair(
                action: step.action, x0: whole(step.first.x), y0: whole(step.first.y), x1: whole(step.second.x), y1: whole(step.second.y),
                width: w, height: h, timeMs: Self.milliseconds(time))), old)
        }
    }

    /// 420 where the Mac did not choose the display.
    private var phoneDensity: CGFloat { CGFloat(density?() ?? 420) }

    private static func milliseconds(_ time: TimeInterval) -> UInt64 { UInt64(max(0, time) * 1000) }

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
