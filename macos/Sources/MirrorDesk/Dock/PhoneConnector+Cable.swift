import MirrorLink

/// What the cable tells: adb's list for phones that allow USB debugging, IOKit for the others.
extension PhoneConnector {
    /// Between two looks whether a restarted phone was unlocked. Android does not tell it over the cable.
    static let unlockPause = Duration.seconds(3)
    /// adb gets this long to list a phone that macOS sees with USB debugging on.
    static let listTime = Duration.seconds(2)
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
            attached = nil
            if Task.isCancelled { return }
            try? await clock.sleep(until: clock.now + pause)
            pause = min(pause * 2, Self.longestPause)
        }
    }

    func usbChanged(_ now: UsbPhones.Seen) {
        seen = now
        // adb knows better.
        if serial == nil { judge() }
    }

    private func listChanged(_ list: [AttachedPhone]) {
        attached = list
        judge()
    }

    private func judge() {
        let onCable = (attached ?? []).filter(\.isOnCable)
        let usable = onCable.filter { $0.state == "device" }
        unlockCheck?.cancel()
        lostCheck?.cancel()
        guard let phone = usable.first, usable.count == 1 else {
            serial = nil
            // adb has other states for a moment, such as "offline" while a phone starts.
            let isWaiting = onCable.contains { $0.state == "unauthorized" || $0.state == "authorizing" }
            if usable.count > 1 { return cableChanged(to: .several) }
            if isWaiting { return cableChanged(to: .notAllowed) }
            if seen.charging, onCable.isEmpty { return cableChanged(to: .chargingOnly) }
            guard seen.debugging, attached != nil else { return cableChanged(to: .none) }
            if facts.cable != .lost { cableChanged(to: .none) }
            let end = clock.now + Self.listTime
            lostCheck = Task { [weak self, clock] in
                do { try await clock.sleep(until: end) } catch { return }
                if self?.attached != nil { self?.cableChanged(to: .lost) }
            }
            return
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
