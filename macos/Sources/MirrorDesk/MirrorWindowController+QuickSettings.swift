import AppKit
import MirrorLink

/// Quick Settings sheet in the Dock app's window (Cmd-4 or the toolbar button).
extension MirrorWindowController {
    var quickSettings: QuickSettingsModel? { overlay?.quickSettings.model }

    func prepareQuickSettings() {
        guard let host = overlay?.quickSettings else { return }
        if let overlay { host.blur.place(under: overlay) }
        overlay?.topStrip.below = { [weak self] in self?.surface }
        overlay?.topStrip.onPull = { [weak self] in self?.pullQuickSettings($0) }
        macHome?.onPull = { [weak self] in self?.pullQuickSettings($0) }
        host.model.onSettings = { [weak self] in self?.openPhoneSettings() }
        host.model.askAboutWifi = { [weak self] in self?.askAboutWifi($0) }
        host.model.onRefresh = { [weak self] in
            self?.session.ask(.getQuickSettings)
        }
        host.model.onSet = { [weak self] control, value in
            self?.onUserActivity()
            self?.session.ask(.setQuickSetting(SetQuickSetting(control: control, value: value)))
        }
        host.model.onOpenChanged = { [weak self, weak host] isOpen in
            guard let self, let host else { return }
            host.setShown(isOpen)
            if isOpen {
                window.makeFirstResponder(host)
            } else if window.firstResponder === host || (window.firstResponder as? NSView)?.isDescendant(of: host) == true {
                focusPicture()
            }
        }
    }

    private var hasQuickSettings: Bool { isMain && connect?.screen == nil && (status == .live || status == .weak) }

    /// The hand comes down from the top of the screen.
    func pullQuickSettings(_ pull: QuickPull) {
        guard hasQuickSettings, let host = overlay?.quickSettings else { return }
        if host.isHidden {
            closeDrawer()
            host.model.onRefresh()
        }
        host.pull(pull)
    }

    /// Without the cable the picture comes over the phone's Wi-Fi.
    private func askAboutWifi(_ goOn: @escaping () -> Void) {
        guard !isOnCable() else { return goOn() }
        let alert = NSAlert()
        alert.messageText = words("Turn off the phone's Wi-Fi?")
        alert.informativeText = words("Mirror uses it for this window. The window loses the phone until you turn Wi-Fi on again on the phone, or connect the cable.")
        alert.addButton(withTitle: words("Turn Off"))
        alert.addButton(withTitle: words("Cancel"))
        alert.beginSheetModal(for: window) { answer in
            MainActor.assumeIsolated { if answer == .alertFirstButtonReturn { goOn() } }
        }
    }

    private func openPhoneSettings() {
        let package = "com.android.settings"
        guard let app = homeCatalog?.info(forPackage: package)?.id else { return }
        // Without a place of its own on Home it grows from the middle.
        let middle = CGRect(x: surface.bounds.midX - 30, y: surface.bounds.midY - 30, width: 60, height: 60)
        launch(app, from: macHome?.iconPlace(of: app, package: package) ?? IconPlace(rect: middle))
    }

    func toggleQuickSettings() {
        guard hasQuickSettings, let model = quickSettings else { return }
        if !model.isOpen {
            closeDrawer()
            switcher?.cancel()
            macHome?.closeOverlays()
        }
        model.toggleOpen()
    }

    func closeQuickSettings() {
        overlay?.quickSettings.close()
    }

    func receivedQuickSettings(_ state: QuickSettingsState) {
        quickSettings?.apply(state)
    }

    func quickSettingsUnsupported() {
        quickSettings?.markUnsupported()
    }
}
