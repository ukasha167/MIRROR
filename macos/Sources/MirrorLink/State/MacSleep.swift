/// Tells when the Mac goes to sleep and wakes up. The app has the real one, because it needs AppKit.
public protocol MacSleep: Sendable {
    /// Calls `changed` for each event, one after the other. The Mac should not sleep before the call
    /// for `willSleep` returned. Runs until the task is cancelled, and leaves nothing behind.
    func watch(_ changed: @escaping @Sendable (MacSleepEvent) async -> Void) async
}

public enum MacSleepEvent: Equatable, Sendable {
    case willSleep, didWake
}
