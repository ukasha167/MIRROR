import MirrorLink

/// What the cable tells: adb's list for phones that allow USB debugging, IOKit for the others.
extension PhoneConnector {
    /// Between two looks whether a restarted phone was unlocked. Android does not tell it over the cable.
    static let unlockPause = Duration.seconds(3)
    private static let longestPause = Duration.seconds(60)

    /// Follows adb's list until it is cancelled.
    func watchCable() async {
        var pause = Duration.seconds(1)
        while !Task.isCancelled, let adb {
            do {
                for try await list in adb.phones() {
                    pause = .seconds(1)
                    listChanged(list)
                }
            } catch {
                // The adb server ended or did not start.
            }
            if Task.isCancelled { return }
            try? await clock.sleep(until: clock.now + pause)
            pause = min(pause * 2, Self.longestPause)
        }
    }

    func chargingChanged(_ isCharging: Bool) {
        charging = isCharging
        // adb knows better.
        if facts.cable == .none || facts.cable == .chargingOnly { cableChanged(to: isCharging ? .chargingOnly : .none) }
    }

    private func listChanged(_ list: [AttachedPhone]) {
        let onCable = list.filter(\.isOnCable)
        let usable = onCable.filter { $0.state == "device" }
        unlockCheck?.cancel()
        guard let phone = usable.first, usable.count == 1 else {
            serial = nil
            // adb has other states for a moment, such as "offline" while a phone starts.
            let isWaiting = onCable.contains { $0.state == "unauthorized" || $0.state == "authorizing" }
            return cableChanged(to: usable.count > 1 ? .several : isWaiting ? .notAllowed : charging && onCable.isEmpty ? .chargingOnly : .none)
        }
        (serial, model) = (phone.serial, phone.model)
        unlockCheck = Task { [weak self] in await self?.waitForUnlock(phone.serial) }
    }

    /// Reports the cable as ready once the phone's storage is open.
    private func waitForUnlock(_ serial: String) async {
        while !Task.isCancelled {
            // An error or an empty answer is no reason to stop here: pairing says what is wrong.
            let answer = try? await adb?.run("getprop sys.user.0.ce_available", serial: serial)
            guard !Task.isCancelled else { return }
            guard answer?.contains("false") == true else { return cableChanged(to: .ready) }
            cableChanged(to: .neverUnlocked)
            try? await clock.sleep(until: clock.now + Self.unlockPause)
        }
    }
}
