import Foundation
import Network

/// Browses for phones that announce Mirror's helper in this network. The Android app announces it.
///
/// It is a trigger too: a phone that joins the Wi-Fi shows up here, and nothing has to look for it again and again.
/// Anybody in the network can announce the same name. The certificate decides who is the paired phone.
public actor BonjourBrowser: LinkTrigger {
    /// `AnnounceChannel.java` and `NSBonjourServices` in scripts/package-macos.sh have the same name.
    public static let service = "_mirror-link._tcp"
    /// A network full of false phones must not cost a connection for each.
    static let most = 8
    static let resolveLimit = Duration.seconds(2)

    private let browse: @Sendable () -> AsyncStream<Set<NWEndpoint>>
    private let resolve: @Sendable (NWEndpoint) async -> NWEndpoint?
    private let clock: any LinkClock
    private var services: Set<NWEndpoint> = []

    public init() {
        self.init(browse: Self.services, resolve: Self.address)
    }

    init(
        browse: @escaping @Sendable () -> AsyncStream<Set<NWEndpoint>>,
        resolve: @escaping @Sendable (NWEndpoint) async -> NWEndpoint?, clock: any LinkClock = SystemLinkClock()
    ) {
        (self.browse, self.resolve, self.clock) = (browse, resolve, clock)
    }

    /// Finds the phones that `watch` sees. Finds none while nobody watches.
    public nonisolated var finder: BonjourFinder {
        BonjourFinder { AsyncStream { feed in
            let task = Task {
                await self.addresses { feed.yield($0) }
                feed.finish()
            }
            feed.onTermination = { _ in task.cancel() }
        } }
    }

    public func watch(_ changed: @escaping @Sendable () async -> Void) async {
        for await now in browse() {
            let isNew = !now.subtracting(services).isEmpty
            services = now
            if isNew { await changed() }
        }
        services = []
    }

    private func addresses(_ found: @escaping @Sendable (NWEndpoint) -> Void) async {
        await withTaskGroup(of: Void.self) { group in
            for service in services.sorted(by: { "\($0)" < "\($1)" }).prefix(Self.most) {
                group.addTask { [resolve, clock] in
                    let address = try? await withDeadline(Self.resolveLimit, clock, else: .notConnected) { await resolve(service) }
                    if let address = address.flatMap({ $0 }) { found(address) }
                }
            }
        }
    }

    // Network framework

    private static func services() -> AsyncStream<Set<NWEndpoint>> {
        AsyncStream { feed in
            let browser = NWBrowser(for: .bonjour(type: service, domain: nil), using: NWParameters())
            browser.browseResultsChangedHandler = { results, _ in feed.yield(Set(results.map(\.endpoint))) }
            browser.stateUpdateHandler = { if case .failed = $0 { feed.finish() } }
            feed.onTermination = { _ in browser.cancel() }
            browser.start(queue: DispatchQueue(label: "dev.mirror.link.bonjour"))
        }
    }

    /// The link looks up no names, so this asks Network framework. A UDP "connection" is ready once its address
    /// is known, and sends nothing to the phone.
    private static func address(of service: NWEndpoint) async -> NWEndpoint? {
        let connection = NWConnection(to: service, using: .udp)
        let (answers, feed) = AsyncStream<NWEndpoint?>.makeStream(bufferingPolicy: .bufferingOldest(1))
        connection.stateUpdateHandler = { [weak connection] state in
            switch state {
            case .ready: feed.yield(connection?.currentPath?.remoteEndpoint)
            case .waiting, .failed: feed.yield(nil)
            case .cancelled: feed.finish()
            default: break
            }
        }
        connection.start(queue: DispatchQueue(label: "dev.mirror.link.resolve"))
        return await withTaskCancellationHandler {
            defer { connection.cancel() }
            for await answer in answers { return answer }
            return nil
        } onCancel: {
            connection.cancel()
        }
    }
}
