import AppKit

/// The strip with the clock, over an app. A swipe down from here opens Quick Settings. All else is for the app: a click or a
/// scroll waits until its first movement tells which of the two it is.
final class TopStripView: NSView {
    private enum Gesture {
        /// The events so far, and where the hand is since the first one, y upwards.
        case waits([NSEvent], CGVector)
        case pulls(CGFloat, HandSpeed)
        case passes
    }

    /// A finger that rests is a long press, and the app has to feel it.
    private static let longestWait = 0.12

    var onPull: (QuickPull) -> Void = { _ in }
    /// The view that the app's events go to.
    var below: () -> NSView? = { nil }
    private var click: Gesture?
    private var start = CGPoint.zero
    private var scroll: Gesture?
    private var limit: DispatchWorkItem?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { below()?.acceptsFirstMouse(for: event) ?? false }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        start = event.locationInWindow
        click = .waits([event], .zero)
        limit?.cancel()
        let limit = DispatchWorkItem { [weak self] in self?.passClick() }
        self.limit = limit
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.longestWait, execute: limit)
    }

    private func passClick() {
        limit?.cancel()
        guard case .waits(let events, _)? = click else { return }
        click = .passes
        events.forEach { below()?.mouseDown(with: $0) }
    }

    override func mouseDragged(with event: NSEvent) {
        let moved = CGVector(dx: event.locationInWindow.x - start.x, dy: event.locationInWindow.y - start.y)
        if case .waits(let events, _)? = click {
            click = .waits(events, moved)
            guard let isPull = Self.isPull(moved) else { return }
            if isPull {
                limit?.cancel()
                click = .pulls(0, HandSpeed())
            } else {
                passClick()
            }
        }
        if case .pulls(_, var speed)? = click {
            speed.moved(to: moved, at: event.timestamp)
            click = .pulls(-moved.dy, speed)
            onPull(.moved(max(0, -moved.dy)))
        } else {
            below()?.mouseDragged(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        passClick()
        if case .pulls(let distance, let speed)? = click {
            onPull(.ended(goes: QuickPull.goes(distance, speed: -speed.at(event.timestamp).dy)))
        } else {
            below()?.mouseUp(with: event)
        }
        click = nil
    }

    /// Nil: not known yet.
    private static func isPull(_ moved: CGVector) -> Bool? {
        max(abs(moved.dx), abs(moved.dy)) < QuickPull.decision ? nil : -moved.dy > abs(moved.dx)
    }

    // MARK: - Two fingers

    override func scrollWheel(with event: NSEvent) {
        if event.phase.contains(.began) { scroll = .waits([], .zero) }
        let isOver = !event.phase.isDisjoint(with: [.ended, .cancelled])
        switch scroll {
        case .waits(var events, var moved)?:
            events.append(event)
            moved = CGVector(dx: moved.dx + event.hand.dx, dy: moved.dy + event.hand.dy)
            scroll = .waits(events, moved)
            let isPull = Self.isPull(moved)
            if isPull == true, !isOver {
                var speed = HandSpeed()
                speed.moved(to: moved, at: event.timestamp)
                scroll = .pulls(-moved.dy, speed)
                onPull(.moved(-moved.dy))
            } else if isPull != nil || isOver {
                scroll = .passes
                events.forEach { below()?.scrollWheel(with: $0) }
            }
        case .pulls(let old, var speed)?:
            // What the trackpad sends after the fingers left is for nobody.
            guard event.momentumPhase.isEmpty else { return }
            let distance = old - event.hand.dy
            speed.moved(to: CGVector(dx: 0, dy: -distance), at: event.timestamp)
            scroll = .pulls(distance, speed)
            if isOver {
                onPull(.ended(goes: event.phase.contains(.ended) && QuickPull.goes(distance, speed: -speed.at(event.timestamp).dy)))
            } else {
                onPull(.moved(max(0, distance)))
            }
        case .passes?, nil:
            below()?.scrollWheel(with: event)
        }
    }

    // MARK: - All else

    override func rightMouseDown(with event: NSEvent) { below()?.rightMouseDown(with: event) }
    override func rightMouseDragged(with event: NSEvent) { below()?.rightMouseDragged(with: event) }
    override func rightMouseUp(with event: NSEvent) { below()?.rightMouseUp(with: event) }
    override func otherMouseDown(with event: NSEvent) { below()?.otherMouseDown(with: event) }
    override func otherMouseDragged(with event: NSEvent) { below()?.otherMouseDragged(with: event) }
    override func otherMouseUp(with event: NSEvent) { below()?.otherMouseUp(with: event) }
    override func magnify(with event: NSEvent) { below()?.magnify(with: event) }
    override func rotate(with event: NSEvent) { below()?.rotate(with: event) }
}
