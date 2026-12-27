import AppKit
import MirrorRenderer
import SwiftUI

/// AppKit host view for Quick Settings that handles Escape to dismiss and animates cleanly.
final class QuickSettingsHostView: NSView {
    let model = QuickSettingsModel()
    /// How much of it is there.
    var onShare: (CGFloat) -> Void = { _ in }
    private var host: NSHostingView<QuickSettingsView>?
    /// The window puts it over the phone's picture.
    let blur = QuickBlur()
    var topInset: CGFloat = 34 {
        didSet {
            guard abs(topInset - oldValue) > 0.5 else { return }
            host?.rootView = content
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        isHidden = true
        alphaValue = 0
        let hosting = NSHostingView(rootView: content)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: trailingAnchor),
            hosting.topAnchor.constraint(equalTo: topAnchor),
            hosting.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        host = hosting
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var content: QuickSettingsView {
        QuickSettingsView(model: model, topInset: topInset) { [weak self] in self?.push($0) }
    }

    // MARK: - The hand

    /// The two fingers that push it up: how far, and how fast.
    private var fingers: (distance: CGFloat, speed: HandSpeed)?

    /// SwiftUI looks for what scrolls, finds nothing here, and would let the event through to the app.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, frame.contains(point) else { return nil }
        switch NSApp?.currentEvent?.type {
        case .scrollWheel, .magnify, .rotate, .rightMouseDown, .otherMouseDown: return self
        default: return super.hitTest(point) ?? self
        }
    }

    /// Nothing of this is for the app under it.
    override func scrollWheel(with event: NSEvent) {
        guard model.isOpen else { return }
        if event.phase.isEmpty, event.momentumPhase.isEmpty {
            if event.hand.dy > 0 { model.close() }
            return
        }
        if event.phase.contains(.began) { fingers = (0, HandSpeed()) }
        guard event.momentumPhase.isEmpty, var now = fingers else { return }
        now.distance += event.hand.dy
        now.speed.moved(to: CGVector(dx: 0, dy: now.distance), at: event.timestamp)
        fingers = now
        guard !event.phase.isDisjoint(with: [.ended, .cancelled]) else { return push(.moved(now.distance)) }
        fingers = nil
        push(.ended(goes: event.phase.contains(.ended) && QuickPull.goes(now.distance, speed: now.speed.at(event.timestamp).dy)))
    }

    override func magnify(with event: NSEvent) {}
    override func rotate(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}

    /// Down from the top of the screen.
    func pull(_ pull: QuickPull) {
        guard !model.isOpen else { return }
        switch pull {
        case .moved(let distance): follow(QuickPull.share(distance))
        case .ended(goes: true): model.open()
        case .ended(goes: false):
            withAnimation(.easeIn(duration: 0.15)) { model.share = 0 }
            setShown(false)
        }
    }

    /// Up again.
    func push(_ push: QuickPull) {
        guard model.isOpen else { return }
        switch push {
        case .moved(let distance): follow(1 - QuickPull.share(distance))
        case .ended(goes: true): model.close()
        case .ended(goes: false):
            withAnimation(.spring(duration: 0.3)) { model.share = 1 }
            setShown(true)
        }
    }

    private func follow(_ share: CGFloat) {
        isHidden = false
        alphaValue = share
        model.share = share
        blur.show(share)
        onShare(share)
    }

    override var acceptsFirstResponder: Bool { !isHidden }

    override func cancelOperation(_ sender: Any?) { model.close() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { model.close() } else { super.keyDown(with: event) }
    }

    func setShown(_ shown: Bool, animated: Bool = true) {
        if shown {
            isHidden = false
            let moves = animated && window?.isVisible == true
            blur.show(1, over: moves ? 0.25 : 0)
            onShare(1)
            guard moves else {
                alphaValue = 1
                return
            }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = MotionSettings.reducesMotion ? 0.14 : 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().alphaValue = 1
            }
        } else {
            guard !isHidden else { return }
            let moves = animated && window?.isVisible == true
            blur.show(0, over: moves ? 0.15 : 0)
            onShare(0)
            guard moves else {
                alphaValue = 0
                isHidden = true
                return
            }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                animator().alphaValue = 0
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    if self?.model.isOpen == false, self?.model.share == 0 { self?.isHidden = true }
                }
            }
        }
    }
}

/// Crisp geometric Bluetooth mark that renders at any scale without missing SF Symbols.
struct BluetoothMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let midX = rect.midX
        let left = rect.minX + rect.width * 0.1
        let right = rect.maxX - rect.width * 0.05
        let upper = rect.minY + rect.height * 0.27
        let lower = rect.minY + rect.height * 0.73
        path.move(to: CGPoint(x: left, y: upper))
        path.addLine(to: CGPoint(x: right, y: lower))
        path.addLine(to: CGPoint(x: midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: midX, y: rect.minY))
        path.addLine(to: CGPoint(x: right, y: upper))
        path.addLine(to: CGPoint(x: left, y: lower))
        return path
    }
}
