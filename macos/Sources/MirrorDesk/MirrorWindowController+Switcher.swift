import AppKit
import MirrorLink

/// The App Switcher over the link. Over adb, and on an Android version without the calls it needs, the older list of
/// apps takes its place (`showOverview`).
extension MirrorWindowController {
    /// Over the video, under the text that tells how the session does.
    func addSwitcher(to content: NSView) {
        guard session.hasTasks else { return }
        let view = SwitcherView()
        view.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            view.topAnchor.constraint(equalTo: surface.topAnchor),
            view.bottomAnchor.constraint(equalTo: surface.bottomAnchor),
        ])
        switcher = view
        view.backdrop = { [weak self] in
            guard let self, !isMacHomeActive else { return nil }
            return watch?.blurredPicture ?? connect?.waves.backdrop?.image
        }
        view.onClose = { [weak self] in
            guard let self else { return }
            if isMacHomeActive { return deckClosed() }
            guard window.firstResponder === switcher || window.firstResponder === window else { return }
            window.makeFirstResponder(surface)
        }
        view.onHome = { [weak self] in
            guard let self else { return }
            if isMacHomeActive { return leaveDeck() }
            switcher?.close(.home)
            showHome()
        }
        let session = self.session
        view.model.ask = { session.ask($0) }
        // A display that the phone makes anew opens this app again.
        view.model.onChoose = { [weak self] in self?.lastApp = $0.package }
        view.model.onEnd = { [weak self] in self?.deckEnded($0.package) }
        // After a reconnect an app may have had no Mirror Home below it.
        view.model.onEmpty = { [weak self] in
            guard let self, usesHome else { return }
            if !isMacHomeActive { coverUntilHome() }
            showHome()
        }
        view.model.onMissing = { [weak self] in self?.tasksAreMissing() }
    }

    /// The Recents button.
    func toggleSwitcher() {
        closeQuickSettings()
        guard let switcher, !lacksTasks else {
            if apps.overview != nil { apps.overview = nil } else { showOverview() }
            return
        }
        if isMacHomeActive { return toggleDeck() }
        guard !switcher.isShown else { return switcher.close(.back) }
        // Without a connection nobody would answer.
        guard status == .live || status == .weak else { return }
        apps.launcherShown = false
        switcher.present()
    }

    func tasksAreMissing() {
        switcher?.model.close()
        lacksTasks = true
        showOverview()
    }
}
