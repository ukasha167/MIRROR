import Foundation
import Network

/// The Bonjour service of Mirror's Android app. That app does not publish one yet, so this has no
/// browser of its own: `browse` gives the addresses of the services it finds, and ends after a few
/// seconds.
public struct BonjourFinder: LinkFinder {
    public let kind = LinkPath.Kind.bonjour
    private let browse: @Sendable () -> AsyncStream<NWEndpoint>

    public init(browse: @escaping @Sendable () -> AsyncStream<NWEndpoint>) {
        self.browse = browse
    }

    public func paths(for phone: PairedPhone) -> AsyncThrowingStream<LinkPath, any Error> {
        AsyncThrowingStream { feed in
            let task = Task {
                for await endpoint in browse() { feed.yield(LinkPath(kind, endpoint)) }
                feed.finish()
            }
            feed.onTermination = { _ in task.cancel() }
        }
    }
}
