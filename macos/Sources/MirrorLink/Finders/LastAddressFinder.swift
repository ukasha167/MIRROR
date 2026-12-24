/// The addresses that worked before.
public struct LastAddressFinder: LinkFinder {
    public let kind = LinkPath.Kind.lastAddress

    public init() {}

    public func paths(for phone: PairedPhone) -> AsyncThrowingStream<LinkPath, any Error> {
        AsyncThrowingStream(phone.addresses.compactMap { LinkPath(kind, host: $0, port: phone.port) })
    }
}
