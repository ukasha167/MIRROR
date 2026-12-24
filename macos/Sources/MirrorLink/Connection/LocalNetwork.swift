import Foundation
import Network

enum LocalNetwork {
    /// Whether macOS keeps this app away from `endpoint`. A plain socket only gets "no route to
    /// host", so this asks Network framework, which knows the reason.
    static func isDenied(_ endpoint: NWEndpoint, within limit: Duration) async -> Bool {
        let connection = NWConnection(to: endpoint, using: .tcp)
        defer { connection.cancel() }
        let (answers, feed) = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingOldest(1))
        connection.stateUpdateHandler = { [weak connection] state in
            switch state {
            case .waiting, .failed: feed.yield(connection?.currentPath?.unsatisfiedReason == .localNetworkDenied)
            case .ready, .cancelled: feed.yield(false)
            default: break
            }
        }
        let queue = DispatchQueue(label: "dev.mirror.link.denied")
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + limit / .seconds(1)) { feed.yield(false) }
        for await answer in answers { return answer }
        return false
    }
}
