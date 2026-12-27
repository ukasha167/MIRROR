import AppKit
import Combine
import QuartzCore

/// Where files were dropped: their icon shrinks into the point and becomes a ring with the percent. The ring turns into a
/// tick when all of them are on the phone, and fades. It takes no clicks.
final class DropRing: NSView {
    private static let side: CGFloat = 46
    /// The app on the phone has the drop and may never ask for the file.
    private static let patience = 6.0

    private let icon = NSImageView()
    private let plate = NSView()
    private let ring = ProgressRing(side: 38, line: 4, color: .white)
    private let tick = NSImageView()
    private var left: [URL]
    private var hasFailed = false
    private(set) var isOver = false
    private var following: Set<AnyCancellable> = []
    private let transfers: TransferCenter
    private let moves: Bool

    /// Not nil once it is over: whether all arrived.
    private(set) var arrived: Bool?
    var percent: Int { ring.percent }

    init(_ files: [URL], _ transfers: TransferCenter, moves: Bool) {
        (left, self.transfers, self.moves) = (files, transfers, moves)
        super.init(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        wantsLayer = true
        plate.wantsLayer = true
        plate.layer?.backgroundColor = CGColor(gray: 0, alpha: 0.62)
        plate.layer?.cornerRadius = Self.side / 2
        plate.frame = bounds.insetBy(dx: (bounds.width - Self.side) / 2, dy: (bounds.height - Self.side) / 2)
        icon.frame = bounds
        icon.image = files.first.map { NSWorkspace.shared.icon(forFile: $0.path) }
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true
        icon.unregisterDraggedTypes()
        tick.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)
        tick.symbolConfiguration = .init(pointSize: 19, weight: .bold)
        tick.contentTintColor = .white
        tick.wantsLayer = true
        tick.alphaValue = 0
        for part in [plate, icon] as [NSView] { addSubview(part) }
        for part in [ring, tick] as [NSView] {
            plate.addSubview(part)
            part.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([part.centerXAnchor.constraint(equalTo: plate.centerXAnchor), part.centerYAnchor.constraint(equalTo: plate.centerYAnchor)])
        }
        setAccessibilityElement(false)
        // The same numbers as in the toolbar, the Dock and the menu bar.
        transfers.$whole.sink { [weak self] whole in MainActor.assumeIsolated { self?.show(whole) } }.store(in: &following)
        transfers.ends.sink { [weak self] end in MainActor.assumeIsolated { self?.ended(end) } }.store(in: &following)
        wait()
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// `point` in `parent`. All of the ring stays inside.
    func show(in parent: NSView, at point: CGPoint) {
        let half = bounds.width / 2, room = parent.bounds.insetBy(dx: half, dy: half)
        let middle = CGPoint(x: min(max(point.x, room.minX), max(room.minX, room.maxX)), y: min(max(point.y, room.minY), max(room.minY, room.maxY)))
        setFrameOrigin(CGPoint(x: middle.x - half, y: middle.y - half))
        parent.addSubview(self)
        appear()
    }

    private func show(_ whole: TransferCenter.Whole?) {
        guard let whole, !isOver else { return }
        (ring.fraction, ring.percent, ring.waits) = (whole.fraction, whole.percent, whole.waits)
    }

    private func ended(_ end: TransferCenter.End) {
        guard !isOver, let index = left.firstIndex(where: { $0 == end.place }) else { return }
        left.remove(at: index)
        if !end.isThere { hasFailed = true }
        if left.isEmpty { finish(!hasFailed) }
    }

    /// The app has taken the drop. It may be a link that needs no file, or the file was there at once.
    func taken() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated { if let self, !self.isMoving { self.finish(!self.hasFailed) } }
        }
    }

    private func wait() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { [weak self] in
            MainActor.assumeIsolated { if let self, !self.isMoving { self.finish(false) } }
        }
    }

    /// Something of it is in the list of what moves, or waits there. `ended` comes for that.
    private var isMoving: Bool { transfers.jobs.contains { job in job.toPhone && left.contains { $0 == job.place } } }

    // MARK: - Motion

    private func appear() {
        icon.alphaValue = 0
        guard moves else { return fade(self, from: 0, to: 1, during: 0.2) }
        fade(icon, from: 1, to: 0, during: 0.22)
        spring(icon, from: 1, to: 0.3)
        fade(plate, from: 0, to: 1, during: 0.18)
        spring(plate, from: 0.3, to: 1)
    }

    private func finish(_ arrived: Bool) {
        guard !isOver else { return }
        (isOver, self.arrived) = (true, arrived)
        following = []
        if arrived {
            (ring.alphaValue, tick.alphaValue) = (0, 1)
            fade(ring, from: 1, to: 0, during: 0.15)
            fade(tick, from: 0, to: 1, during: 0.15)
            if moves { spring(tick, from: 0.4, to: 1) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (arrived ? 0.9 : 0)) { [weak self] in
            MainActor.assumeIsolated { self?.leave() }
        }
    }

    private func leave() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            animator().alphaValue = 0
        } completionHandler: { [weak self] in MainActor.assumeIsolated { self?.removeFromSuperview() } }
    }

    private func fade(_ view: NSView, from old: Float, to new: Float, during time: Double) {
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue, fade.duration) = (old, new, time)
        view.layer?.add(fade, forKey: "fade")
    }

    /// Around its middle, although AppKit's layers grow from their lower left corner.
    private func spring(_ view: NSView, from old: CGFloat, to new: CGFloat) {
        func scaled(_ scale: CGFloat) -> CATransform3D {
            let size = view.bounds.size
            return CATransform3DScale(CATransform3DMakeTranslation(size.width * (1 - scale) / 2, size.height * (1 - scale) / 2, 0), scale, scale, 1)
        }
        // Response 0.35, damping 0.75.
        let spring = CASpringAnimation(perceptualDuration: 0.35, bounce: 0.25)
        spring.keyPath = "transform"
        (spring.fromValue, spring.toValue, spring.duration) = (scaled(old), scaled(new), spring.settlingDuration)
        view.layer?.add(spring, forKey: "size")
    }
}
