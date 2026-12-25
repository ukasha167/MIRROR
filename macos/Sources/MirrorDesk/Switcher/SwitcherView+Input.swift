import AppKit

/// Mouse, trackpad and keyboard, for the App Switcher only. Nothing of it reaches the phone as input.
extension SwitcherView {
    /// A drag, or two fingers on the trackpad. The first points decide its direction.
    struct Gesture {
        enum Axis { case undecided, along, up }
        var axis = Axis.undecided
        /// The app under the pointer at the start.
        let card: UInt32?
        var moved = CGVector.zero
        /// The front of the row at the start.
        let front: CGFloat
        var speed = HandSpeed()
    }

    private static let slop: CGFloat = 4
    /// Points a second.
    private static let flick: CGFloat = 700
    /// Seconds between two steps of a mouse wheel.
    private static let wheelPause = 0.12

    /// The card on top at this point, its header included.
    func index(at point: CGPoint) -> Int? {
        cards.indices.first { index in
            var area = rect(index)
            area.size.height += SwitcherLayout.header
            return !cards[index].layer.isHidden && area.contains(point)
        }
    }

    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        begin(at: point(event), time: event.timestamp)
    }

    override func mouseDragged(with event: NSEvent) { move(by: CGVector(dx: event.deltaX, dy: -event.deltaY), time: event.timestamp) }

    override func mouseUp(with event: NSEvent) {
        guard let gesture else { return }
        if gesture.axis != .undecided { return finish(at: event.timestamp) }
        self.gesture = nil
        click(at: point(event))
    }

    /// On a card its app comes to the front. Beside the cards is Home, as on an iPhone.
    func click(at point: CGPoint) {
        if let index = index(at: point) { model.choose(index) } else { onHome() }
    }

    override func rightMouseDown(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}

    // MARK: - Trackpad and wheel

    override func scrollWheel(with event: NSEvent) {
        // The row has its own way to roll on.
        guard event.momentumPhase.isEmpty else { return }
        if event.phase.isEmpty { return wheel(event) }
        if event.phase.contains(.began) { begin(at: point(event), time: event.timestamp) }
        // The cards follow the fingers, whichever way the user lets pages scroll.
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let delta = CGVector(dx: event.scrollingDeltaX * sign, dy: -event.scrollingDeltaY * sign)
        // The last event of a gesture has no movement, and would hide how fast it was.
        if delta != .zero { move(by: delta, time: event.timestamp) }
        if !event.phase.isDisjoint(with: [.ended, .cancelled]) { finish(at: event.timestamp) }
    }

    /// Each step of a mouse wheel is one card.
    private func wheel(_ event: NSEvent) {
        let delta = event.scrollingDeltaX != 0 ? event.scrollingDeltaX : event.scrollingDeltaY
        guard delta != 0, event.timestamp - wheelRest > Self.wheelPause else { return }
        wheelRest = event.timestamp
        land(on: front.target + (delta > 0 ? -1 : 1), speed: 0)
    }

    // MARK: - One gesture

    func begin(at point: CGPoint, time: TimeInterval) {
        // The hand stops a row that still rolls.
        front.set(front.value)
        gesture = Gesture(card: index(at: point).map { cards[$0].id }, front: front.value)
        gesture?.speed.moved(to: .zero, at: time)
    }

    func move(by delta: CGVector, time: TimeInterval) {
        guard var now = gesture else { return }
        now.moved.dx += delta.dx
        now.moved.dy += delta.dy
        now.speed.moved(to: now.moved, at: time)
        if now.axis == .undecided, max(abs(now.moved.dx), abs(now.moved.dy)) > Self.slop {
            now.axis = abs(now.moved.dy) > abs(now.moved.dx) && now.card != nil ? .up : .along
        }
        gesture = now
        switch now.axis {
        case .undecided: break
        case .along:
            front.set(SwitcherLayout.resist(now.front + now.moved.dx / layout.step, count: cards.count))
            still { place() }
        case .up:
            // Down there is nothing, so the card resists.
            cards.first { $0.id == now.card }?.lift.set(now.moved.dy > 0 ? now.moved.dy : now.moved.dy / 5)
            still { place() }
        }
    }

    func finish(at time: TimeInterval) {
        guard let now = gesture else { return }
        gesture = nil
        let speed = now.speed.at(time)
        switch now.axis {
        case .undecided: land(on: front.value, speed: 0)
        case .along: land(on: front.value, speed: speed.dx / layout.step)
        case .up:
            guard let index = cards.firstIndex(where: { $0.id == now.card }) else { return }
            cards[index].lift.velocity = speed.dy
            let isFar = now.moved.dy > bounds.height * 0.27 && speed.dy > -Self.flick
            if isFar || speed.dy > Self.flick && now.moved.dy > 15 {
                model.end(index)
            } else {
                cards[index].lift.aim(0)
                clock.run()
            }
        }
    }

    /// The row rolls on to a card, from the speed of the hand.
    private func land(on place: CGFloat, speed: CGFloat) {
        front.aim(SwitcherLayout.landing(from: place, speed: speed, count: cards.count), response: 0.42, velocity: speed)
        clock.run()
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
        switch event.keyCode {
        // Older apps are on the left.
        case 123: select(by: 1)
        case 124: select(by: -1)
        case 36, 76, 49: if !event.isARepeat { model.choose(model.selected) }
        case 51, 117: if !event.isARepeat { model.end(model.selected) }
        case 53: close(.back)
        default: break
        }
    }

    /// The first key only shows what is selected.
    private func select(by step: Int) {
        if usesKeys { model.moveSelection(by: step) }
        let isFirst = !usesKeys
        pressedKey()
        if isFirst { front.aim(CGFloat(model.selected), response: 0.4); clock.run() }
    }
}
