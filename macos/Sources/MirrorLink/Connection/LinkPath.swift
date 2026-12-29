import Foundation
import Network

/// One way to reach the helper.
public struct LinkPath: Hashable, Sendable {
    public enum Kind: Sendable {
        case usb, lastAddress, gateway, bonjour, wireless
    }

    public let kind: Kind
    /// An IP address and a port. The link looks up no names.
    public let endpoint: NWEndpoint
    /// The port the helper listens on, when the finder learned it. On USB the endpoint has the
    /// port on the Mac instead.
    public let helperPort: UInt16?

    public init(_ kind: Kind, _ endpoint: NWEndpoint, helperPort: UInt16? = nil) {
        self.kind = kind
        self.endpoint = endpoint
        self.helperPort = helperPort
    }

    /// Nil when `host` is empty or the port is 0.
    public init?(_ kind: Kind, host: String, port: UInt16, helperPort: UInt16? = nil) {
        guard !host.isEmpty, let port = NWEndpoint.Port(rawValue: port), port != .any else { return nil }
        self.init(kind, .hostPort(host: NWEndpoint.Host(host), port: port), helperPort: helperPort)
    }
}

extension LinkPath: CustomStringConvertible {
    public var description: String { "\(endpoint) (\(kind))" }
}
