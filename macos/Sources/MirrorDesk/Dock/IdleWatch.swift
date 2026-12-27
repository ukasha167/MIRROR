import Foundation
import MirrorLink

/// Watches a live session for inactivity and fires after `limit` (10 minutes) without user input.
/// Uses `LinkClock` so tests can advance time without waiting.
@MainActor
final class IdleWatch {
    static let timeout = Duration.seconds(600)

    var onIdle: () -> Void = {}

    private let clock: any LinkClock
    private let limit: Duration
    private var isActive = false
    private var lastActivity: Duration
    private var task: Task<Void, Never>?

    init(clock: any LinkClock = SystemLinkClock(), limit: Duration = IdleWatch.timeout) {
        self.clock = clock
        self.limit = limit
        lastActivity = clock.now
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        task?.cancel()
        task = nil
        guard active else { return }
        lastActivity = clock.now
        schedule()
    }

    /// Cheap to call on every click, scroll or key: only records the timestamp.
    func noteActivity() {
        lastActivity = clock.now
    }

    func stop() {
        isActive = false
        task?.cancel()
        task = nil
    }

    private func schedule() {
        let deadline = lastActivity + limit
        task = Task { [weak self, clock] in
            do { try await clock.sleep(until: deadline) } catch { return }
            self?.check()
        }
    }

    private func check() {
        guard isActive else { return }
        if clock.now - lastActivity < limit {
            schedule()
            return
        }
        isActive = false
        task = nil
        onIdle()
    }
}
