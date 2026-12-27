import AppKit
import MirrorRenderer
import SwiftUI

/// AppKit host view for Quick Settings that handles Escape to dismiss and animates cleanly.
final class QuickSettingsHostView: NSView {
    let model = QuickSettingsModel()
    private var host: NSHostingView<QuickSettingsView>?
    /// iOS blurs the whole screen behind its Control Centre. A wide window stays clear, as on a Mac.
    private let blur = NSVisualEffectView()
    var topInset: CGFloat = 34 {
        didSet {
            guard abs(topInset - oldValue) > 0.5 else { return }
            host?.rootView = QuickSettingsView(model: model, topInset: topInset)
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        isHidden = true
        alphaValue = 0
        blur.blendingMode = .withinWindow
        blur.material = .fullScreenUI
        blur.state = .active
        blur.appearance = NSAppearance(named: .darkAqua)
        blur.autoresizingMask = [.width, .height]
        addSubview(blur)
        let hosting = NSHostingView(rootView: QuickSettingsView(model: model, topInset: topInset))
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

    override func layout() {
        super.layout()
        blur.frame = bounds
        blur.isHidden = QuickSettingsLayout(bounds.size, topInset: topInset).isWide
    }

    override var acceptsFirstResponder: Bool { !isHidden }

    override func cancelOperation(_ sender: Any?) { model.close() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { model.close() } else { super.keyDown(with: event) }
    }

    func setShown(_ shown: Bool, animated: Bool = true) {
        if shown {
            isHidden = false
            guard animated, window?.isVisible == true else {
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
            guard animated, window?.isVisible == true else {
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
                    if self?.model.isOpen == false { self?.isHidden = true }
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
