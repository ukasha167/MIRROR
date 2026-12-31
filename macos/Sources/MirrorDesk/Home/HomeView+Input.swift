import AppKit

/// Clicks, swipes and keys on Home.
extension HomeView {
    /// Two fingers, or a drag on a free place. The first points decide what it moves.
    struct Swipe {
        enum Axis { case undecided, pages, list, quick }
        var axis = Axis.undecided
        var moved = CGVector.zero
        let page: CGFloat
        var speed = HandSpeed()
        /// Where a mouse went down.
        var start = CGPoint.zero
    }

    private static let slop: CGFloat = 5
    /// The app list follows the hand over this part of the height.
    static let listReach: CGFloat = 0.42
    /// Lists a second that a hand can give the app list, however hard it flicks.
    private static let listSpeed: CGFloat = 3

    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if selected != nil { select(nil) }
        endDrag(drops: false)
        let point = point(event)
        if let item = item(at: point) {
            pressed = item.key
            cells[item.key]?.press(true)
        }
        beginSwipe(at: event.timestamp)
        swipe?.start = point
    }

    override func mouseDragged(with event: NSEvent) {
        let point = point(event)
        if drag != nil { return moveDrag(to: point, at: event.timestamp) }
        guard let swipe else { return }
        if let pressed {
            guard hypot(point.x - swipe.start.x, point.y - swipe.start.y) > 8 else { return }
            release()
            self.swipe = nil
            if let item = catalog.order.find(pressed) { beginDrag(item, at: point) }
            return
        }
        moveSwipe(to: CGVector(dx: point.x - swipe.start.x, dy: point.y - swipe.start.y), at: event.timestamp)
    }

    override func mouseUp(with event: NSEvent) {
        if drag != nil { return endDrag(drops: true) }
        if let key = pressed {
            release()
            swipe = nil
            if let item = catalog.order.find(key) { open(item) }
            return
        }
        endSwipe(at: event.timestamp)
    }

    private func release() {
        if let pressed { cells[pressed]?.press(false) }
        pressed = nil
    }

    func open(_ item: HomeItem) {
        guard let cell = cells[item.key] else { return }
        let place = cell.iconFrame.offsetBy(dx: frame(of: cell).minX, dy: frame(of: cell).minY)
        switch item {
        case .app(let app): onLaunch(app, IconPlace(rect: place))
        case .folder(let folder):
            crossFade()
            self.folder.open(folder.id, from: place)
            clock.run()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let item = item(at: point(event)) else { return }
        NSMenu.popUpContextMenu(menu(for: item), with: event, for: self)
    }

    // MARK: - Two fingers and wheel

    override func scrollWheel(with event: NSEvent) {
        guard drag == nil, !folder.isOpen, event.momentumPhase.isEmpty else { return }
        if event.phase.isEmpty { return wheel(event) }
        if event.phase.contains(.began) { beginSwipe(at: event.timestamp) }
        guard let swipe else { return }
        let delta = event.hand
        if delta != .zero { moveSwipe(to: CGVector(dx: swipe.moved.dx + delta.dx, dy: swipe.moved.dy + delta.dy), at: event.timestamp) }
        if !event.phase.isDisjoint(with: [.ended, .cancelled]) { endSwipe(at: event.timestamp) }
    }

    /// A mouse wheel has no fingers to follow.
    private func wheel(_ event: NSEvent) {
        if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) {
            turn(to: currentPage + (event.scrollingDeltaX < 0 ? 1 : -1))
        } else if event.scrollingDeltaY < 0 {
            openList()
        } else if event.scrollingDeltaY > 0, !hasOverlay {
            onPull(.ended(goes: true))
        }
    }

    // MARK: - One swipe

    func beginSwipe(at time: Double) {
        dropPull()
        page.set(page.value)
        swipe = Swipe(page: page.value)
        swipe?.speed.moved(to: .zero, at: time)
    }

    /// The end of the last swipe went to somebody else, and Quick Settings would stay halfway.
    private func dropPull() {
        guard swipe?.axis == .quick else { return }
        swipe = nil
        onPull(.ended(goes: false))
    }

    func moveSwipe(to moved: CGVector, at time: Double) {
        guard var now = swipe else { return }
        now.moved = moved
        now.speed.moved(to: moved, at: time)
        if now.axis == .undecided, max(abs(moved.dx), abs(moved.dy)) > Self.slop {
            now.axis = abs(moved.dx) >= abs(moved.dy) ? .pages : moved.dy < 0 && listShare.value == 0 ? .quick : .list
        }
        swipe = now
        switch now.axis {
        case .undecided: return
        case .quick: return onPull(.moved(max(0, -moved.dy)))
        case .pages:
            let place = now.page - moved.dx / max(1, spots.grid.width), last = CGFloat(pageCount - 1)
            page.set(place < 0 ? place * 0.3 : place > last ? last + (place - last) * 0.3 : place)
            capsule.show(page: min(max(Int(page.value.rounded()), 0), pageCount - 1), of: pageCount, rests: false)
        case .list:
            if moved.dy > 0 { list.prepare() }
            listShare.set(min(1, max(0, moved.dy / (bounds.height * Self.listReach))))
        }
        still { place() }
    }

    func endSwipe(at time: Double) {
        guard let now = swipe else { return }
        swipe = nil
        let speed = now.speed.at(time)
        switch now.axis {
        case .quick: onPull(.ended(-now.moved.dy, speed: -speed.dy))
        case .undecided: turn(to: Int(page.value.rounded()))
        case .pages:
            let start = Int(now.page.rounded()), quick = -speed.dx / max(1, spots.grid.width)
            // A quick hand turns the page also after a short way.
            let target = abs(quick) > 0.5 ? start + (quick > 0 ? 1 : -1) : HomeLayout.pageAfterScroll(startPage: start, position: page.value, pageCount: pageCount)
            page.velocity = quick
            turn(to: target)
        case .list:
            let quick = speed.dy / (bounds.height * Self.listReach)
            if quick > 1 || quick > -1 && listShare.value > 0.4 { openList() } else { closeList() }
            limitList(quick)
        }
    }

    /// The list goes on from the speed of the hand, but never beyond its end.
    func limitList(_ speed: CGFloat) {
        let most = min(Self.listSpeed, 0.9 * 2 * .pi / listShare.response * abs(listShare.target - listShare.value))
        listShare.velocity = min(max(speed, -most), most)
    }

    func turn(to target: Int) {
        let target = min(max(target, 0), pageCount - 1)
        if target != Int(page.value.rounded()) { crossFade() }
        page.aim(CGFloat(target), response: reducesMotion() ? 0.01 : 0.36)
        drawingChanged()
        capsule.show(page: target, of: pageCount, rests: true)
        clock.run()
    }

    // MARK: - App list and folder

    var hasOverlay: Bool { listShare.target > 0 || folder.isOpen }

    func connectList() {
        list.onClose = { [weak self] in self?.closeList() }
        list.onUninstall = { [weak self] in self?.offerUninstall($0) }
        list.onLaunch = { [weak self] app, place in self?.onLaunch(app, place) }
        list.onPull = { [weak self] share in
            guard let self else { return }
            listShare.set(share)
            still { self.place() }
        }
        list.onLetGo = { [weak self] speed in
            guard let self else { return }
            if speed < -1 || speed < 1 && listShare.value < 0.65 { closeList() } else { openList() }
            limitList(speed)
        }
        list.onCarry = { [weak self] app, point in
            guard let self else { return }
            closeList()
            beginDrag(.app(app), at: point)
        }
        list.onCarried = { [weak self] point, time in self?.moveDrag(to: point, at: time) }
        list.onDropped = { [weak self] in self?.endDrag(drops: true) }
    }

    func connectFolder() {
        folder.onClose = { [weak self] in
            guard let self else { return }
            crossFade()
            window?.makeFirstResponder(self)
            clock.run()
        }
        folder.onLaunch = { [weak self] app, place in self?.onLaunch(app, place) }
        folder.onCarry = { [weak self] app, point in self?.beginDrag(.app(app), at: point) }
        folder.onCarried = { [weak self] point, time in self?.moveDrag(to: point, at: time) }
        folder.onDropped = { [weak self] in self?.endDrag(drops: true) }
    }

    /// With `typing` the keyboard goes to the search field.
    func openList(typing text: String? = nil) {
        dropPull()
        swipe = nil
        folder.close()
        list.prepare()
        crossFade()
        listShare.aim(1, response: reducesMotion() ? 0.01 : 0.4)
        list.enter(typing: text)
        clock.run()
        onLook()
    }

    func closeList() {
        crossFade()
        listShare.aim(0, response: reducesMotion() ? 0.01 : 0.36)
        window?.makeFirstResponder(self)
        clock.run()
        onLook()
    }

    func closeOverlays() {
        if listShare.target > 0 { closeList() }
        folder.close()
    }

    /// An app covers Home now, so nobody sees it.
    func resetOverlays() {
        dropPull()
        swipe = nil
        endAlert()
        listShare.set(0)
        list.leave()
        folder.leave()
        still { place() }
        onLook()
    }
}

extension NSEvent {
    /// How far two fingers moved, y upwards, whichever way the user lets pages scroll.
    var hand: CGVector {
        let sign: CGFloat = isDirectionInvertedFromDevice ? 1 : -1
        return CGVector(dx: scrollingDeltaX * sign, dy: -scrollingDeltaY * sign)
    }
}
