import Foundation

/// Sessions without the phone: how long they wait for it.
extension PhoneLink {
    /// The phone releases a display after 70 s of silence.
    static let giveUpAfter = Duration.seconds(70)

    /// Waits for the session that was lost first. Each one has its own 70 s.
    func giveUpLater() {
        giveUp?.cancel()
        giveUp = nil
        let since = sessions.values.compactMap(\.lostAt).min() ?? clock.now
        giveUp = Task { [weak self, clock] in
            do { try await clock.sleep(until: since + Self.giveUpAfter) } catch { return }
            await self?.giveUpLost()
        }
    }

    private func giveUpLost() {
        guard !Task.isCancelled else { return }
        let due = sessions.filter { $0.value.lostAt.map { $0 + Self.giveUpAfter <= clock.now } ?? false }
        if due.count == sessions.count { return handle(.gaveUp) }
        for (id, entry) in due {
            sessions[id] = nil
            Task { await entry.session.giveUp() }
        }
        reportHealth()
        if state == .reconnecting { giveUpLater() }
    }
}
