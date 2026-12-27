import AppKit
import MirrorLink

/// Quick Settings sheet in the Dock app's window (Cmd-4 or the toolbar button).
extension MirrorWindowController {
    var quickSettings: QuickSettingsModel? { overlay?.quickSettings.model }

    func prepareQuickSettings() {
        guard let host = overlay?.quickSettings else { return }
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

    func toggleQuickSettings() {
        guard isMain, connect?.screen == nil, status == .live || status == .weak, let model = quickSettings else { return }
        if !model.isOpen {
            closeDrawer()
            switcher?.cancel()
            macHome?.closeOverlays()
        }
        model.toggleOpen()
    }

    func closeQuickSettings() {
        quickSettings?.close()
    }

    func receivedQuickSettings(_ state: QuickSettingsState) {
        quickSettings?.apply(state)
    }

    func quickSettingsUnsupported() {
        quickSettings?.markUnsupported()
    }
}
