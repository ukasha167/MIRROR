import Foundation
import Network

/// The phones that announce Mirror's helper. `browse` gives their addresses, and ends after a few seconds.
/// `BonjourBrowser` has the real one.
public struct BonjourFinder: LinkFinder {
    public let kind = LinkPath.Kind.bonjour
    private let browse: @Sendable () -> AsyncStream<NWEndpoint>

    public init(browse: @escaping @Sendable () -> AsyncStream<NWEndpoint>) {
        self.browse = browse
    }

    public func paths(for phone: PairedPhone) -> AsyncThrowingStream<LinkPath, any Error> {
        AsyncThrowingStream { feed in
            let task = Task {
                for await endpoint in browse() { feed.yield(LinkPath(kind, endpoint, helperPort: endpoint.port)) }
                feed.finish()
            }
            feed.onTermination = { _ in task.cancel() }
        }
    }
}

extension NWEndpoint {
    fileprivate var port: UInt16? {
        guard case .hostPort(_, let port) = self else { return nil }
        return port.rawValue
    }
}
