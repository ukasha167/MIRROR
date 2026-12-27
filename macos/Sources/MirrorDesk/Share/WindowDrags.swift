import AppKit
import MirrorLink
import MirrorRenderer

/// The drags of one window: files from the Mac into the app that shows, and what an app gives out of the window.
@MainActor
final class WindowDrags: NSObject {
    /// An app needs a moment to see where the finger is before it goes up.
    private static let settle = 0.08
    /// Longer than any app needs to say yes or no.
    private static let patience = 4.0

    private let center: ShareCenter
    private let surface: MirrorSurfaceView
    /// The phone's display that shows an app, or nil when there is none that could take a drop.
    let display: () -> Int?
    private let showsApp: () -> Bool
    /// Files for the phone's Download folder.
    private let download: ([URL]) -> Void
    /// An app has the files.
    var onTaken: () -> Void = {}

    private var drag: DragIn?
    private var dragged: [URL] = []
    private var offered: Set<UUID> = []

    /// What the phone's app drags now.
    private var phoneIsDragging = false
    private var out: Out?
    private enum Out {
        /// The finger went up in the corner, and the phone will say what it held.
        case asked(NSEvent)
        /// A drag on the Mac.
        case mac
        /// The button is up, or the phone had nothing.
        case over
    }
    private var promises: [FilePromise] = []

    init(_ center: ShareCenter, _ surface: MirrorSurfaceView, display: @escaping () -> Int?, showsApp: @escaping () -> Bool,
         download: @escaping ([URL]) -> Void) {
        (self.center, self.surface, self.display, self.showsApp, self.download) = (center, surface, display, showsApp, download)
        super.init()
        center.add(self)
        surface.drops = self
        surface.onDragOut = { [weak self] in self?.dragsOut($0) ?? false }
        surface.onDragOutUp = { [weak self] in self?.buttonUp() ?? false }
    }

    func phoneLost() {
        perform(drag?.timedOut() ?? [])
        drag = nil
        phoneIsDragging = false
    }

    // MARK: - From the Mac

    private func step(_ change: (inout DragIn) -> [DragIn.Action]) {
        guard var now = drag else { return }
        let actions = change(&now)
        drag = now.isOver ? nil : now
        perform(actions)
    }

    private func perform(_ actions: [DragIn.Action]) {
        for action in actions {
            switch action {
            case .press: surface.dragFinger(.down, at: nil)
            case .move(let point): surface.dragFinger(.move, at: point)
            case .release(let point):
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.settle) { [surface] in surface.dragFinger(.up, at: point) }
            case .takeBack:
                surface.dragFinger(.move, at: nil)
                surface.dragFinger(.up, at: nil)
            case .accepted: onTaken()
            case .download: download(dragged)
            }
        }
    }

    func phone(_ state: DragState) {
        guard drag?.id == state.drag else { return }
        let new: DragIn.Step = switch state.step {
        case .ready: .ready
        case .started: .started
        case .accepted: .accepted
        case .refused: .refused
        case .failed: .failed
        }
        step { $0.phone(new) }
    }

    func wanted(_ file: UUID) { if offered.contains(file) { step { $0.wanted() } } }

    // MARK: - From the phone

    func phoneDrags(_ isActive: Bool) { phoneIsDragging = isActive }

    /// True: the movement belongs to a drag that has left the window.
    private func dragsOut(_ event: NSEvent) -> Bool {
        switch out {
        case .asked:
            out = .asked(event)
            return true
        case .mac, .over: return true
        case nil:
            guard phoneIsDragging, center.isReady, !surface.bounds.contains(surface.convert(event.locationInWindow, from: nil)) else { return false }
            phoneIsDragging = false
            out = .asked(event)
            // Our corner takes the drop.
            surface.dragFinger(.move, at: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.settle) { [surface] in surface.dragFinger(.up, at: nil) }
            surface.fingerIsGone()
            return true
        }
    }

    /// True: the phone's finger is up already.
    private func buttonUp() -> Bool {
        defer { out = nil }
        return out != nil
    }

    func taken(_ items: ShareCenter.Items) {
        guard case .asked(let event) = out else { return }
        let writers = FilePromise.writers(for: items, center) { promises.append($0) }
        // AppKit starts a drag only while the button is down.
        guard !writers.isEmpty, NSEvent.pressedMouseButtons != 0 else {
            out = .over
            return
        }
        let point = surface.convert(event.locationInWindow, from: nil)
        let dragged = writers.enumerated().map { index, writer in
            let item = NSDraggingItem(pasteboardWriter: writer.0)
            let offset = CGFloat(index) * 4
            item.setDraggingFrame(CGRect(x: point.x - 32 + offset, y: point.y - 32 + offset, width: 64, height: 64), contents: writer.1)
            return item
        }
        out = .mac
        surface.beginDraggingSession(with: dragged, event: event, source: self)
    }
}

extension WindowDrags: SurfaceDrops {
    func entered(_ files: [URL], at point: CGPoint) -> Bool {
        dragged = files
        offered = []
        drag = nil
        // What the phone gave does not go back to it.
        if case .mac = out { return false }
        guard center.isReady, showsApp(), let display = display() else { return true }
        let offers = files.compactMap(ShareOffer.init(file:))
        // Apps take no folders. All of it goes to Download then.
        guard offers.count == files.count, (1...100).contains(offers.count) else { return true }
        offered = Set(offers.map(\.id))
        let new = DragIn(id: center.nextRequest(), at: point)
        drag = new
        center.send(center.offer(offers) + [PrepareDrag(drag: new.id, display: UInt32(clamping: display), files: UInt8(clamping: offers.count))])
        return true
    }

    func moved(to point: CGPoint) { step { $0.moved(to: point) } }

    func left() { step { $0.left() } }

    func dropped(at point: CGPoint) {
        guard let id = drag?.id else { return download(dragged) }
        step { $0.dropped(at: point) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { [weak self] in
            if self?.drag?.id == id { self?.step { $0.timedOut() } }
        }
    }
}

extension WindowDrags: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { out = nil }
}
