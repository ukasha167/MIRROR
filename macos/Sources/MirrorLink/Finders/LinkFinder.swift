import Foundation

/// Knows one way to find the paired phone. It only names paths: `LinkSearch` tries them.
public protocol LinkFinder: Sendable {
    var kind: LinkPath.Kind { get }
    /// Paths as they turn up. It ends when there are no more, so that a search can end.
    func paths(for phone: PairedPhone) -> AsyncThrowingStream<LinkPath, any Error>
}

/// Notices events after which a search can find more than before.
public protocol LinkTrigger: Sendable {
    /// Calls `changed` after each event. Runs until the task is cancelled, and leaves nothing behind.
    func watch(_ changed: @escaping @Sendable () async -> Void) async
}

extension AsyncThrowingStream where Element == LinkPath, Failure == any Error {
    init(_ paths: [LinkPath]) {
        self.init { feed in
            paths.forEach { feed.yield($0) }
            feed.finish()
        }
    }
}
