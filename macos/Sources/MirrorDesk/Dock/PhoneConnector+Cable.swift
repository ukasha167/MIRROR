import MirrorLink

/// What the cable tells: adb's list for phones that allow USB debugging, IOKit for the others.
extension PhoneConnector {
    /// Between two looks whether a restarted phone was unlocked. Android does not tell it over the cable.
    static let unlockPause = Duration.seconds(3)
    /// adb gets this long to list a phone that macOS sees with USB debugging on. Longer than `UsbPhones` takes
    /// to tell that a cable was pulled.
    static let listTime = Duration.seconds(3)
    /// A cable that breaks again and again is not reset again and again.
    private static let resetPause = Duration.seconds(60)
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

    /// Works out the state of the cable from adb's list and from what macOS sees.
    func judge() {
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
            // "detached": the user took the phone from adb, for another program.
            guard seen.debugging, attached != nil, !onCable.contains(where: { $0.state == "detached" }) else { return cableChanged(to: .none) }
            if facts.cable != .lost { cableChanged(to: .none) }
            let end = clock.now + Self.listTime
            lostCheck = Task { [weak self, clock] in
                do { try await clock.sleep(until: end) } catch { return }
                await self?.phoneIsLost()
            }
            return
        }
        (serial, model) = (phone.serial, phone.model)
        unlockCheck = Task { [weak self] in await self?.waitForUnlock(phone.serial) }
    }

    /// First Mirror resets the USB port. When that does not help, only the user can.
    private func phoneIsLost() async {
        guard attached != nil else { return }
        let isRecent = lastReset.map { clock.now - $0 < Self.resetPause } ?? false
        guard isWatched, !isRecent else { return cableChanged(to: .lost) }
        lastReset = clock.now
        let isReset = await resetUsb()
        // adb may have found the phone meanwhile.
        guard !Task.isCancelled else { return }
        if isReset { judge() } else { cableChanged(to: .lost) }
    }

    /// Android 14, as Android counts its versions.
    private static let oldestAndroid = 34

    /// Reports the cable as ready once the phone's storage is open.
    private func waitForUnlock(_ serial: String) async {
        while !Task.isCancelled {
            // An error or an empty answer is no reason to stop here: pairing says what is wrong.
            let answer = try? await adb?.run("getprop sys.user.0.ce_available", serial: serial)
            guard !Task.isCancelled else { return }
            guard answer?.contains("false") == true else {
                let version = try? await adb?.run("getprop ro.build.version.sdk", serial: serial)
                guard !Task.isCancelled else { return }
                let isOld = version.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }.map { $0 < Self.oldestAndroid } ?? false
                return cableChanged(to: isOld ? .tooOld : .ready)
            }
            cableChanged(to: .neverUnlocked)
            try? await clock.sleep(until: clock.now + Self.unlockPause)
        }
    }
}
