import MirrorLink

/// Searching again: when the user asks for it, and by itself while the window is on screen.
extension PhoneConnector {
    func watchedChanged() {
        guard isWatched else { return stopRetrying() }
        tryAgain()
        if serial == nil { judge() }
    }

    /// The user wants the phone now.
    func tryAgain() {
        waitFromNow()
        stopRetrying()
        change {
            $0.failures = 0
            if case .failed = $0.setUp { $0.setUp = nil }
        }
        pairFirstPhone()
        guard facts.phone != nil, !facts.isReachable, let link else { return }
        Task { await link.link.searchNow() }
    }

    func stopRetrying() {
        retry?.cancel()
        retry = nil
        retries = 0
    }

    func retryLater() {
        retry?.cancel()
        // A broken session searches by itself, without a pause.
        guard isWatched, facts.phone != nil, !facts.isReachable, facts.session != .broken, !facts.isPaused, let link else { return }
        let end = clock.now + Self.retryPauses[min(retries, Self.retryPauses.count - 1)]
        retries += 1
        retry = Task { [clock] in
            do { try await clock.sleep(until: end) } catch { return }
            await link.link.searchNow()
        }
    }
}
