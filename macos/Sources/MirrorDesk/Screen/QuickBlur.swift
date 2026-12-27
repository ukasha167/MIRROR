import AppKit
import CoreImage

/// iOS blurs the screen behind its Control Centre so little that the icons can still be told apart. The materials of macOS
/// blur far more. A background filter reaches only the views beside its own, so this one goes right over the phone's picture
/// and not into the view with the pieces.
final class QuickBlur: NSView {
    private static let radius: CGFloat = 9
    private static let path = "backgroundFilters.blur.inputRadius"
    private(set) var share: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerUsesCoreImageFilters = true
        layer?.masksToBounds = true
        isHidden = true
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return }
        filter.setDefaults()
        filter.name = "blur"
        filter.setValue(0, forKey: kCIInputRadiusKey)
        backgroundFilters = [filter]
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Right under `view`, and as large.
    func place(under view: NSView) {
        guard let parent = view.superview else { return }
        translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(self, positioned: .below, relativeTo: view)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: view.leadingAnchor), trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topAnchor.constraint(equalTo: view.topAnchor), bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    /// `share`: 1 is all of it. It costs nothing while it is 0.
    func show(_ share: CGFloat, over time: TimeInterval = 0) {
        guard share != self.share, let layer else { return }
        let old = self.share * Self.radius
        self.share = share
        isHidden = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated { if self?.share == 0 { self?.isHidden = true } }
        }
        layer.setValue(share * Self.radius, forKeyPath: Self.path)
        if time > 0 {
            let change = CABasicAnimation(keyPath: Self.path)
            (change.fromValue, change.toValue, change.duration) = (old, share * Self.radius, time)
            layer.add(change, forKey: "blur")
        } else {
            layer.removeAnimation(forKey: "blur")
        }
        CATransaction.commit()
    }
}
