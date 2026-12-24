import Darwin
import Foundation
import Network

/// An IP address and a port, and how to connect a TCP socket to it.
struct SocketAddress {
    private var storage = sockaddr_storage()
    private let length: socklen_t
    private let interface: UInt32

    /// The link knows its phones by address. It looks up no names.
    init(_ endpoint: NWEndpoint) throws(LinkFailure) {
        guard case .hostPort(let host, let port) = endpoint else {
            throw .unreachable("\(endpoint) is not an address and a port")
        }
        switch host {
        case .ipv4(let address):
            var v4 = sockaddr_in()
            v4.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            v4.sin_family = sa_family_t(AF_INET)
            v4.sin_port = port.rawValue.bigEndian
            Self.copy(address.rawValue, to: &v4.sin_addr)
            length = socklen_t(v4.sin_len)
            interface = Self.index(address.interface)
            withUnsafeMutableBytes(of: &storage) { $0.storeBytes(of: v4, as: sockaddr_in.self) }
        case .ipv6(let address):
            var v6 = sockaddr_in6()
            v6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            v6.sin6_family = sa_family_t(AF_INET6)
            v6.sin6_port = port.rawValue.bigEndian
            Self.copy(address.rawValue, to: &v6.sin6_addr)
            interface = Self.index(address.interface)
            v6.sin6_scope_id = interface
            length = socklen_t(v6.sin6_len)
            withUnsafeMutableBytes(of: &storage) { $0.storeBytes(of: v6, as: sockaddr_in6.self) }
        default:
            throw .unreachable("\(host) is a name. Expected an IP address")
        }
    }

    /// Non-blocking, and sends out of the address's interface, whatever the routing table says.
    func makeSocket() throws(LinkFailure) -> Int32 {
        let descriptor = socket(Int32(storage.ss_family), SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw .unreachable("no socket: \(String(cString: strerror(errno)))") }
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        Self.set(descriptor, SOL_SOCKET, SO_NOSIGPIPE, 1)
        Self.set(descriptor, IPPROTO_TCP, TCP_NODELAY, 1)
        // An idle link has no pings, so a phone that walked away would stay "ready" for ever. One
        // packet every two minutes costs its battery nothing that can be measured.
        Self.set(descriptor, SOL_SOCKET, SO_KEEPALIVE, 1)
        Self.set(descriptor, IPPROTO_TCP, TCP_KEEPALIVE, 120)
        Self.set(descriptor, IPPROTO_TCP, TCP_KEEPINTVL, 10)
        Self.set(descriptor, IPPROTO_TCP, TCP_KEEPCNT, 3)
        if interface != 0 {
            let isV4 = Int32(storage.ss_family) == AF_INET
            Self.set(descriptor, isV4 ? IPPROTO_IP : IPPROTO_IPV6, isV4 ? IP_BOUND_IF : IPV6_BOUND_IF, Int32(bitPattern: interface))
        }
        return descriptor
    }

    /// 0, or an errno. `EINPROGRESS` means that `finishConnecting` has to wait for the answer.
    func connect(_ descriptor: Int32) -> Int32 {
        let result = withUnsafePointer(to: storage) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(descriptor, $0, length) }
        }
        return result == 0 ? 0 : errno
    }

    /// Waits until the other side answered or someone shut the socket down. 0, or an errno.
    static func finishConnecting(_ descriptor: Int32) -> Int32 {
        var wait = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
        while poll(&wait, 1, -1) < 0 { if errno != EINTR { return errno } }
        var error: Int32 = 0
        var size = socklen_t(MemoryLayout<Int32>.size)
        return getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &error, &size) == 0 ? error : errno
    }

    private static func set(_ descriptor: Int32, _ level: Int32, _ option: Int32, _ value: Int32) {
        var value = value
        setsockopt(descriptor, level, option, &value, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func index(_ interface: NWInterface?) -> UInt32 {
        interface.map { UInt32(clamping: $0.index) } ?? 0
    }

    private static func copy<Address>(_ bytes: Data, to address: inout Address) {
        withUnsafeMutableBytes(of: &address) { to in _ = bytes.copyBytes(to: to) }
    }
}
