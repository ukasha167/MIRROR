import AppKit
import QuartzCore

/// Remove and Uninstall while an icon is in the hand.
extension HomeView {
    /// The buttons stand where the clock is.
    var coversStatus: Bool { !dropBar.drops.isEmpty }

    /// The phone knows whether an app can be uninstalled, so that button comes a moment later.
    func offerDrops(for item: HomeItem) {
        let isOnHome = catalog.order.find(item.key) != nil || item.apps.contains { catalog.order.locationOf($0) != nil }
        showDrops(isOnHome ? [.remove] : [])
        guard case .app(let app) = item else { return }
        catalog.checkUninstall(app) { [weak self] isAllowed in
            guard let self, isAllowed, drag?.item == item else { return }
            showDrops(dropBar.drops + [.uninstall])
        }
    }

    func showDrops(_ drops: [HomeDrop]) {
        guard drops != dropBar.drops else { return }
        dropBar.show(drops, zoom: zoom, moves: !reducesMotion())
        onLook()
    }

    /// Over a button the icon gets small, and Home stays as it was.
    func aimAtDrops(_ drag: inout IconDrag, at point: CGPoint) -> Bool {
        let old = dropBar.aimed, new = dropBar.drop(at: point, zoom: zoom)
        dropBar.aim(new)
        if old != new { resize(drag.cell, to: new == nil ? 1.12 : 0.72) }
        guard new != nil else { return false }
        (drag.over, drag.onto, drag.edgeSince) = (nil, nil, nil)
        drag.order = drag.start
        return true
    }

    private func resize(_ cell: HomeCell, to scale: CGFloat) {
        let old = cell.layer.presentation()?.transform ?? cell.layer.transform
        let new = CATransform3DMakeScale(scale, scale, 1)
        still { cell.layer.transform = new }
        if reducesMotion() { return }
        let spring = CASpringAnimation(perceptualDuration: 0.28, bounce: 0.15)
        spring.keyPath = "transform"
        (spring.fromValue, spring.toValue) = (old, new)
        cell.layer.add(spring, forKey: "size")
    }

    /// The icon shrinks into the button.
    func vanish(_ cell: HomeCell) {
        guard !reducesMotion(), window?.isVisible == true else { return cell.layer.removeFromSuperlayer() }
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { cell.layer.removeFromSuperlayer() } }
        let shrink = CABasicAnimation(keyPath: "transform.scale"), fade = CABasicAnimation(keyPath: "opacity")
        (shrink.toValue, fade.toValue) = (0.1, 0)
        for each in [shrink, fade] {
            each.duration = 0.2
            each.fillMode = .forwards
            each.isRemovedOnCompletion = false
            cell.layer.add(each, forKey: each.keyPath)
        }
        CATransaction.commit()
    }

    // MARK: - Uninstall

    func askToUninstall(_ app: HomeAppId) {
        endAlert()
        let info = catalog.info(for: app), name = info?.label ?? app.packageName
        let alert = HomeAlertView(
            title: words("Uninstall \"\(name)\"?"), message: info?.isWork == true
                ? words("This also deletes the app's data from the work profile on your phone.") : words("This also deletes the app's data from your phone."),
            action: words("Uninstall"), onConfirm: { [weak self] in self?.uninstall(app, name) }, onEnd: { [weak self] in self?.endAlert() })
        self.alert = alert
        alert.panel.scene = self
        alert.panel.show(backdrop?.image, blurred: backdrop?.image)
        alert.zoom = zoom
        alert.frame = bounds
        addSubview(alert)
        alert.layoutSubtreeIfNeeded()
        if !reducesMotion() { alert.appear() }
        window?.makeFirstResponder(alert)
    }

    func endAlert() {
        guard let old = alert else { return }
        alert = nil
        window?.makeFirstResponder(self)
        guard window?.isVisible == true else { return old.removeFromSuperview() }
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.18
            old.animator().alphaValue = 0
        } completionHandler: { MainActor.assumeIsolated { old.removeFromSuperview() } }
    }

    private func uninstall(_ app: HomeAppId, _ name: String) {
        say(words("Uninstalling \(name)..."))
        catalog.uninstall(app) { [weak self] result in
            guard let self else { return }
            guard result.outcome == .done else { return say(words("\(name) was not uninstalled. Try it on the phone.")) }
            // The phone's new list of apps follows.
            catalog.edit { $0.remove(app) }
            say(words("\(name) is uninstalled"))
        }
    }
}
