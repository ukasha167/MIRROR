import Foundation
import Network
import SystemConfiguration

/// The router of each network interface. On the phone's hotspot the router is the phone.
///
/// It reads the routers per interface and not the default route: a VPN replaces the default route
/// and would hide the phone.
public struct GatewayFinder: LinkFinder {
    struct Gateway: Hashable {
        let interface: String
        let address: String
    }

    public let kind = LinkPath.Kind.gateway
    /// The `IPv4` dictionaries of all network services, by their key in the dynamic store.
    private let services: @Sendable () -> [String: [String: any Sendable]]

    public init() {
        self.init(services: Self.systemServices)
    }

    init(services: @escaping @Sendable () -> [String: [String: any Sendable]]) {
        self.services = services
    }

    public func paths(for phone: PairedPhone) -> AsyncThrowingStream<LinkPath, any Error> {
        AsyncThrowingStream(Self.gateways(in: services()).compactMap { gateway in
            // The scope sends the connection out of this interface, whatever the routing table says.
            guard let address = IPv4Address("\(gateway.address)%\(gateway.interface)"), address.interface != nil,
                  let port = NWEndpoint.Port(rawValue: phone.port) else { return nil }
            return LinkPath(kind, .hostPort(host: .ipv4(address), port: port))
        })
    }

    /// The interfaces that have a router, without VPNs.
    package static func interfaces() -> [String] {
        Array(Set(gateways(in: systemServices()).map(\.interface))).sorted()
    }

    /// A VPN's own interface leads to the VPN's server and never to the phone.
    private static let tunnels = ["utun", "ipsec", "ppp", "tun", "tap", "gif", "stf", "lo"]

    static func gateways(in services: [String: [String: any Sendable]]) -> [Gateway] {
        var found: [Gateway] = []
        for (_, service) in services.sorted(by: { $0.key < $1.key }) {
            guard let interface = service["InterfaceName"] as? String, let router = service["Router"] as? String,
                  let address = IPv4Address(router), address != .any, !address.isLoopback,
                  !tunnels.contains(where: interface.hasPrefix) else { continue }
            let gateway = Gateway(interface: interface, address: router)
            if !found.contains(gateway) { found.append(gateway) }
        }
        return found
    }

    private static func systemServices() -> [String: [String: any Sendable]] {
        let pattern = "State:/Network/Service/[^/]+/IPv4" as CFString
        guard let store = SCDynamicStoreCreate(nil, "Mirror" as CFString, nil, nil),
              let values = SCDynamicStoreCopyMultiple(store, nil, [pattern] as CFArray) as? [String: [String: Any]] else { return [:] }
        return values.mapValues { service in
            service.compactMapValues { $0 as? String }
        }
    }
}
