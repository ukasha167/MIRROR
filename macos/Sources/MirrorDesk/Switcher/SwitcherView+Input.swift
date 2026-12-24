import AppKit

/// Mouse, trackpad and keyboard, for the App Switcher only. Nothing of it reaches the phone as input.
extension SwitcherView {
    /// A drag, or two fingers on the trackpad. The first points decide its direction.
    struct Gesture {
        enum Axis { case undecided, along, up }
        var axis = Axis.undecided
        /// The card under the pointer at the start.
        let index: Int?
        var moved = CGSize.zero
        let startScroll: CGFloat
        /// The last step up and its time, for a flick.
        var speed: CGFloat = 0
        var lastTime: TimeInterval
    }

    private static let slop: CGFloat = 4
    /// Points per second.
    private static let flick: CGFloat = 900
    /// Fingers that rested this many seconds before they left did not flick.
    private static let flickAge: TimeInterval = 0.1

    private func index(at point: CGPoint) -> Int? { layout.index(at: point, of: cards.count, scroll: scroll) }

    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        begin(at: point(event), time: event.timestamp)
    }

    override func mouseDragged(with event: NSEvent) { move(by: CGSize(width: event.deltaX, height: -event.deltaY), time: event.timestamp) }

    override func mouseUp(with event: NSEvent) {
        guard let gesture else { return }
        if gesture.axis != .undecided { return finish(at: event.timestamp) }
        self.gesture = nil
        click(at: point(event))
    }

    /// On a card its app comes to the front. On its button the app ends. Beside the cards all closes.
    func click(at point: CGPoint) {
        guard let index = index(at: point) else { return model.close() }
        let origin = layout.frame(index, of: cards.count, scroll: scroll).origin
        let inside = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        if cards[index].closeFrame.insetBy(dx: -4, dy: -4).contains(inside) { model.end(index) } else { model.choose(index) }
    }

    override func rightMouseDown(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) { hovered = index(at: point(event)) }
    override func mouseExited(with event: NSEvent) { hovered = nil }

    // MARK: - Trackpad and wheel

    override func scrollWheel(with event: NSEvent) {
        let delta = CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY)
        if event.phase.contains(.began) { begin(at: point(event), time: event.timestamp) }
        if gesture != nil, !event.phase.isEmpty {
            // The card follows the fingers, whichever way the user lets pages scroll.
            let up = event.isDirectionInvertedFromDevice ? -delta.height : delta.height
            // The last event of a gesture has no movement, and would hide how fast it was.
            if delta != .zero { move(by: CGSize(width: delta.width, height: up), time: event.timestamp) }
            if !event.phase.isDisjoint(with: [.ended, .cancelled]) { finish(at: event.timestamp) }
            return
        }
        // A row that was flicked rolls on. A wheel has one direction, and the row has the other.
        if event.momentumPhase.isEmpty || lastAxisWasAlong {
            scroll(to: scroll - (delta.width != 0 ? delta.width : event.momentumPhase.isEmpty ? delta.height : 0), animated: false)
        }
    }

    // MARK: - One gesture

    func begin(at point: CGPoint, time: TimeInterval) {
        gesture = Gesture(index: index(at: point), startScroll: scroll, lastTime: time)
    }

    func move(by delta: CGSize, time: TimeInterval) {
        guard var now = gesture else { return }
        now.moved.width += delta.width
        now.moved.height += delta.height
        if time > now.lastTime { now.speed = delta.height / (time - now.lastTime) }
        now.lastTime = time
        if now.axis == .undecided, max(abs(now.moved.width), abs(now.moved.height)) > Self.slop {
            now.axis = abs(now.moved.height) > abs(now.moved.width) && now.index != nil ? .up : .along
            lastAxisWasAlong = now.axis == .along
        }
        gesture = now
        switch now.axis {
        case .undecided: break
        case .along: settle(animated: false) { setScroll(now.startScroll - now.moved.width) }
        case .up:
            // Down there is nothing, so the card resists.
            let lift = now.moved.height > 0 ? now.moved.height : now.moved.height / 4
            still { place(lift: now.index.map { ($0, lift) }) }
        }
    }

    func finish(at time: TimeInterval) {
        guard let now = gesture else { return }
        gesture = nil
        guard now.axis == .up, let index = now.index else { return }
        let far = now.moved.height > layout.card.height * 0.4
        let isFlick = now.speed > Self.flick && now.moved.height > 20 && time - now.lastTime < Self.flickAge
        if far || isFlick { model.end(index) } else { settle(animated: true) }
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 123: model.moveSelection(by: -1)
        case 124: model.moveSelection(by: 1)
        case 36, 76, 49: if !event.isARepeat { model.choose(model.selected) }
        case 51, 117: if !event.isARepeat { model.end(model.selected) }
        case 53: model.close()
        default: break
        }
    }
}
