import AppKit
import Combine

/// The toolbar's button for the recent files. While files move it is a ring that shows how far all of them are together.
final class TransferButton: ChromeButton {
    private let ring = ProgressRing(side: 24, line: 2, color: .labelColor)
    private var plain: (image: NSImage?, help: String?) = (nil, nil)
    private var following: AnyCancellable?
    /// Something began to move, or nothing does any more.
    var onMove: (Bool) -> Void = { _ in }
    var fraction: Double? { ring.isHidden ? nil : ring.fraction }
    var percent: Int? { ring.isHidden ? nil : ring.percent }

    func follow(_ center: TransferCenter) {
        guard following == nil else { return }
        plain = (image, toolTip)
        ring.isHidden = true
        addSubview(ring)
        NSLayoutConstraint.activate([ring.centerXAnchor.constraint(equalTo: centerXAnchor), ring.centerYAnchor.constraint(equalTo: centerYAnchor)])
        following = center.$whole.removeDuplicates().sink { [weak self] whole in MainActor.assumeIsolated { self?.show(whole) } }
    }

    private func show(_ whole: TransferCenter.Whole?) {
        let label = NavigationButtons.Button.shelf.label
        guard let whole else {
            guard !ring.isHidden else { return }
            ring.isHidden = true
            onMove(false)
            (image, toolTip) = plain
            cell?.setAccessibilityLabel(label)
            return
        }
        if ring.isHidden {
            ring.isHidden = false
            image = nil
            onMove(true)
        }
        (ring.fraction, ring.percent, ring.waits) = (whole.fraction, whole.percent, whole.waits)
        let words = "\(whole.name): \(whole.percent)%"
        if toolTip != words {
            toolTip = words
            cell?.setAccessibilityLabel("\(label), \(words)")
        }
    }
}
