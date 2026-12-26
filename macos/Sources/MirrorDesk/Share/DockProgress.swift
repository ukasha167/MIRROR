import AppKit
import MirrorLink

/// The ring on the app's icon in the Dock while files move.
@MainActor
final class DockProgress {
    private let tile: NSDockTile
    private let view = DockRing()

    init(tile: NSDockTile = NSApp.dockTile) { self.tile = tile }

    func show(_ whole: TransferCenter.Whole?) {
        guard let whole else {
            guard tile.contentView != nil else { return }
            tile.contentView = nil
            tile.badgeLabel = nil
            return tile.display()
        }
        guard tile.contentView == nil || view.percent != whole.percent || view.waits != whole.waits else { return }
        (view.percent, view.waits) = (whole.percent, whole.waits)
        tile.contentView = view
        tile.badgeLabel = "\(whole.percent)%"
        tile.display()
    }
}

final class DockRing: NSView {
    var percent = 0
    var waits = false

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage.draw(in: bounds)
        let side = min(bounds.width, bounds.height)
        let ring = CGRect(x: bounds.midX - side * 0.28, y: bounds.midY - side * 0.28, width: side * 0.56, height: side * 0.56)
        NSColor.black.withAlphaComponent(0.45).setFill()
        NSBezierPath(ovalIn: ring.insetBy(dx: -side * 0.08, dy: -side * 0.08)).fill()
        let track = NSBezierPath(ovalIn: ring)
        track.lineWidth = side * 0.08
        NSColor.white.withAlphaComponent(0.3).setStroke()
        track.stroke()
        let arc = NSBezierPath()
        arc.appendArc(withCenter: CGPoint(x: ring.midX, y: ring.midY), radius: ring.width / 2, startAngle: 90,
                      endAngle: 90 - 360 * CGFloat(max(percent, 1)) / 100, clockwise: true)
        arc.lineWidth = side * 0.08
        arc.lineCapStyle = .round
        NSColor.white.withAlphaComponent(waits ? 0.5 : 1).setStroke()
        arc.stroke()
    }
}

/// Tells the phone what its Live Update shows: at most once a second, and nothing for what is over in a moment.
@MainActor
final class PhoneNotice {
    private static let pause = 1.0
    private let send: (ShowProgress) -> Void
    private var newest: TransferCenter.Whole?
    private var isShown = false
    private var timer: DispatchWorkItem?

    init(send: @escaping (ShowProgress) -> Void) { self.send = send }

    func show(_ whole: TransferCenter.Whole?) {
        newest = whole
        if whole == nil {
            timer?.cancel()
            timer = nil
            if isShown { send(ShowProgress(title: "", toPhone: false, done: 0, total: 0)) }
            isShown = false
        } else if timer == nil {
            wait()
        }
    }

    private func wait() {
        let work = DispatchWorkItem { [weak self] in self?.tell() }
        timer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause, execute: work)
    }

    private func tell() {
        timer = nil
        guard let newest, newest.total > 0 else { return }
        send(ShowProgress(title: String(newest.name.prefix(60)), toPhone: newest.toPhone, done: UInt64(clamping: newest.done), total: UInt64(clamping: newest.total)))
        self.newest = nil
        isShown = true
    }
}
