import AppKit

/// Mouse and trackpad near the left and right edges. A click or a scroll there waits until its first movement
/// tells whether it goes back, and then goes to the phone from its beginning if not.
extension MirrorSurfaceView {
    /// A click that waits.
    struct HeldClick {
        var swipe: EdgeSwipe
        let down: NSEvent
        var last: CGPoint
        var limit: DispatchWorkItem?
    }

    /// A scroll that waits.
    struct HeldScroll {
        var swipe: EdgeSwipe
        let start: CGPoint
        let time: TimeInterval
    }

    /// A finger that rests is a long press, and the phone has to feel it.
    private static let longestWait = 0.12

    private func swipe(at point: CGPoint) -> EdgeSwipe? {
        guard onBackSwipe != nil, takesBackSwipes, bounds.contains(point) else { return nil }
        return EdgeSwipe(x: point.x, width: bounds.width)
    }

    // MARK: - Click and drag

    /// True: the click waits.
    func edgeDown(_ event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        guard let swipe = swipe(at: point) else { return false }
        let limit = DispatchWorkItem { [weak self] in self?.passClick() }
        heldClick = HeldClick(swipe: swipe, down: event, last: point, limit: limit)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.longestWait, execute: limit)
        return true
    }

    /// True: the movement is not for the phone.
    func edgeDragged(_ event: NSEvent) -> Bool {
        guard var held = heldClick else { return false }
        let point = convert(event.locationInWindow, from: nil)
        let step = held.swipe.move(CGVector(dx: point.x - held.last.x, dy: point.y - held.last.y))
        held.last = point
        heldClick = held
        switch step {
        case .wait: return true
        case .pass:
            passClick()
            return false
        case .back(let distance):
            held.limit?.cancel()
            onBackSwipe?(.moved(fromLeft: held.swipe.edge == .left, distance: distance, y: point.y, goesBack: held.swipe.goesBack))
            return true
        }
    }

    /// True: it was a swipe back, or one that the user took back.
    func edgeUp() -> Bool {
        guard let held = heldClick else { return false }
        guard held.swipe.isBack else {
            passClick()
            return false
        }
        heldClick = nil
        onBackSwipe?(.ended(goesBack: held.swipe.goesBack))
        return true
    }

    func passClick() {
        guard let held = heldClick, !held.swipe.isBack else { return }
        held.limit?.cancel()
        heldClick = nil
        press(held.down)
    }

    // MARK: - Two fingers

    /// True: the event is not for the phone, or waits.
    func edgeScrolled(_ event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        switch Self.phase(of: event) {
        case .began:
            heldScroll = swipe(at: point).map { HeldScroll(swipe: $0, start: event.locationInWindow, time: event.timestamp) }
            return heldScroll != nil
        case .changed:
            guard var held = heldScroll else { return false }
            let step = held.swipe.move(event.hand)
            heldScroll = held
            switch step {
            case .wait: return true
            case .back(let distance):
                onBackSwipe?(.moved(fromLeft: held.swipe.edge == .left, distance: distance, y: point.y, goesBack: held.swipe.goesBack))
                return true
            case .pass:
                heldScroll = nil
                scroll(.began, at: held.start, by: .zero, time: held.time)
                scroll(.changed, at: held.start, by: scrolling().content(held.swipe.travel, isNatural: event.isDirectionInvertedFromDevice), time: event.timestamp)
                return true
            }
        case .ended, .cancelled:
            guard let held = heldScroll else { return false }
            heldScroll = nil
            if held.swipe.isBack { onBackSwipe?(.ended(goesBack: held.swipe.goesBack && event.phase.contains(.ended))) }
            return true
        case .none, .momentum, .rest:
            return false
        }
    }
}
