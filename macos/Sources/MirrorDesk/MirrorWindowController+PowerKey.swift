import MirrorRenderer

/// Panel-off mode. A power press puts the phone to sleep while its panel is already dark, so the
/// user sees nothing (Phase 1 hand test). The first press wakes the phone and turns its panel on;
/// the mirror keeps running. Later presses are left alone, so the user can still put the phone to
/// sleep.
extension MirrorWindowController {
    func watchPowerKey() {
        stopWatchingPowerKey()
        guard panelOffWanted else { return }
        let watcher = PowerKeyWatcher(adbPath: adb, serial: phone.serial)
        watcher.onPress = { [weak self] in
            Task { @MainActor in self?.powerPressed() }
        }
        do {
            try watcher.start()
            powerWatcher = watcher
        } catch {
            onStatus?("Power key watch failed: \(error)")
        }
    }

    func stopWatchingPowerKey() {
        powerWatcher?.stop()
        powerWatcher = nil
    }

    private func powerPressed() {
        guard panelOffWanted else { return }
        panelOffWanted = false
        stopWatchingPowerKey()
        runAdb(["-s", phone.serial, "shell", "input", "keyevent", "KEYCODE_WAKEUP"])
        session.sendControl(ScrcpyControlEncoder.setDisplayPower(on: true))
    }
}
