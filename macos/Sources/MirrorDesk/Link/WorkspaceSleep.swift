import AppKit
import MirrorLink

/// The Mac's sleep, from NSWorkspace.
public struct WorkspaceSleep: MacSleep {
    /// macOS waits for the observer, and so does the main thread. Closing sockets takes far less.
    private static let limit = DispatchTimeInterval.seconds(1)

    private let center: NotificationCenter

    public init() { self.init(center: NSWorkspace.shared.notificationCenter) }

    init(center: NotificationCenter) { self.center = center }

    public func watch(_ changed: @escaping @Sendable (MacSleepEvent) async -> Void) async {
        let (events, feed) = AsyncStream<(MacSleepEvent, DispatchSemaphore)>.makeStream()
        let observers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { _ in
                let done = DispatchSemaphore(value: 0)
                guard case .enqueued = feed.yield((.willSleep, done)) else { return }
                _ = done.wait(timeout: .now() + Self.limit)
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { _ in
                feed.yield((.didWake, DispatchSemaphore(value: 0)))
            },
        ]
        defer { observers.forEach(center.removeObserver) }
        for await (event, done) in events {
            await changed(event)
            done.signal()
        }
    }
}
