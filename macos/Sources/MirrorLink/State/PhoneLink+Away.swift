import Foundation

/// Sessions without the phone: how long they wait for it, and what the Mac's sleep does to them.
extension PhoneLink {
    /// The phone releases a display after 70 s of silence.
    static let giveUpAfter = Duration.seconds(70)

    /// Waits for the session that was lost first. Each one has its own 70 s.
    func giveUpLater() {
        giveUp?.cancel()
        giveUp = nil
        guard !isAsleep else { return }
        let since = sessions.values.compactMap(\.lostAt).min() ?? clock.now
        giveUp = Task { [weak self, clock] in
            do { try await clock.sleep(until: since + Self.giveUpAfter) } catch { return }
            await self?.giveUpLost()
        }
    }

    private func giveUpLost() {
        guard !isAsleep, !Task.isCancelled else { return }
        let due = sessions.filter { $0.value.lostAt.map { $0 + Self.giveUpAfter <= clock.now } ?? false }
        if due.count == sessions.count { return handle(.gaveUp) }
        for (id, entry) in due {
            sessions[id] = nil
            Task { await entry.session.giveUp() }
        }
        reportHealth()
        if state == .reconnecting { giveUpLater() }
    }

    func handle(_ event: MacSleepEvent) async {
        switch event {
        case .willSleep: await sleep()
        case .didWake: wake()
        }
    }

    /// Closes every connection. The phone keeps the sessions for 70 s. Nothing connects before
    /// `wake`, also when macOS runs the app for a moment in between.
    private func sleep() async {
        isAsleep = true
        stopSearch()
        giveUp?.cancel()
        giveUp = nil
        dropIdle()
        closeFiles()
        handle(.helperLost)
        for entry in sessions.values { await entry.session.dropConnections() }
    }

    /// The time asleep does not count: the user had no chance to see the phone come back.
    private func wake() {
        isAsleep = false
        for id in sessions.keys where sessions[id]?.lostAt != nil { sessions[id]?.lostAt = clock.now }
        if state == .reconnecting { giveUpLater() }
        searchNow()
    }
}
