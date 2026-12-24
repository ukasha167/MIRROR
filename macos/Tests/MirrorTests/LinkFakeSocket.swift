import Foundation
import Network
@testable import MirrorLink

/// The phone's end of one connection, over real TLS on loopback.
actor LinkFakeSocket {
    nonisolated let connection: NWConnection
    private var reader = FrameReader(from: .mac)
    private var chunk = Data()

    init(_ connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        connection.start(queue: queue)
    }

    func next() async throws -> LinkMessage? {
        while true {
            if let message = try reader.next(from: &chunk) { return message }
            guard let more = try await receive() else { return nil }
            chunk = more
        }
    }

    func open(_ channel: Channel) { reader.open(channel) }

    nonisolated func send(_ message: some LinkPayload) {
        guard let frame = try? message.frame() else { return }
        send(frame)
    }

    nonisolated func send(_ bytes: Data) {
        connection.send(content: bytes, completion: .idempotent)
    }

    /// Closes the way a program that exits does.
    nonisolated func close() { connection.cancel() }

    private func receive() async throws -> Data? {
        try await withCheckedThrowingContinuation { done in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, complete, error in
                if let error { done.resume(throwing: error) } else { done.resume(returning: complete && data == nil ? nil : data ?? Data()) }
            }
        }
    }
}

/// A TLS listener on a free loopback port. One listener is one path to the fake phone.
final class LinkFakeListener: Sendable {
    let port: UInt16
    private let listener: NWListener

    /// `mac` is the only certificate it lets in.
    init(identity: MacIdentity, mac: Data, accept: @escaping @Sendable (LinkFakeSocket) -> Void) async throws {
        let queue = DispatchQueue(label: "fake phone")
        let parameters = LinkTLS.parameters(identity: try identity.makeTLSIdentity(), peer: mac, queue: queue)
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { accept(LinkFakeSocket($0, queue: queue)) }
        port = try await withCheckedThrowingContinuation { done in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    done.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    done.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    /// Returns when the port refuses connections.
    func stop() async {
        await withCheckedContinuation { done in
            listener.stateUpdateHandler = { [listener] state in
                guard state == .cancelled else { return }
                listener.stateUpdateHandler = nil
                done.resume()
            }
            listener.cancel()
        }
    }
}

/// Connects with TLS and no certificate, sends Hello, and returns what the phone answers.
func linkAnswerWithoutCertificate(port: UInt16) async throws -> Data {
    let tls = NWProtocolTLS.Options()
    let queue = DispatchQueue(label: "no certificate")
    sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, done in done(true) }, queue)
    let connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port) ?? .any, using: NWParameters(tls: tls))
    connection.start(queue: queue)
    defer { connection.cancel() }
    connection.send(content: Golden.frame(.hello), completion: .idempotent)
    return await withCheckedContinuation { done in
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in done.resume(returning: data ?? Data()) }
    }
}
