import Network

/// Another Wi-Fi, a new address range on the hotspot, Wi-Fi that came back, a Mac that woke up.
public struct NetworkTrigger: LinkTrigger {
    public init() {}

    public func watch(_ changed: @escaping @Sendable () async -> Void) async {
        let monitor = NWPathMonitor()
        let (paths, feed) = AsyncStream<NWPath>.makeStream(bufferingPolicy: .bufferingNewest(1))
        monitor.pathUpdateHandler = { feed.yield($0) }
        monitor.start(queue: DispatchQueue(label: "dev.mirror.link.network"))
        defer { monitor.cancel() }
        // The first path is the present, not a change.
        var known: NWPath?
        for await path in paths {
            defer { known = path }
            guard let known, known != path, path.status == .satisfied else { continue }
            await changed()
        }
    }
}
