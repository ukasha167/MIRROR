import CMirrorTLS
import Foundation
import Network
import os

/// The socket below a `LinkConnection`: TLS 1.3, bytes in, bytes out, and one error type.
///
/// `connect` and `read` wait in the kernel, so one wake-up brings a whole message. Call them on one
/// thread at a time that may wait, never in a task. Everything else returns at once, on any thread.
final class TLSSocket: @unchecked Sendable {
    /// More than any burst of input, so a connection that reaches it is dead. `SEND_LIMIT` in Rust.
    static let sendLimit = 4 * 1024 * 1024
    /// What `sendAll` gives to the network at once.
    private static let part = 256 * 1024

    private let endpoint: NWEndpoint
    private let credentials: LinkCredentials
    /// Only for a network that takes no more bytes.
    private let sending = DispatchQueue(label: "dev.mirror.link.send", qos: .userInitiated)

    private struct State {
        var descriptor: Int32 = -1
        /// Set once, after the handshake began. It lives as long as this object.
        var tls: OpaquePointer?
        var closed = false
    }
    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    init(_ endpoint: NWEndpoint, credentials: LinkCredentials) {
        self.endpoint = endpoint
        self.credentials = credentials
    }

    deinit {
        // Nobody reads or writes any more: each of them holds this object.
        let state = state.withLockUnchecked { $0 }
        if let tls = state.tls { mirror_tls_free(tls) }
        if state.descriptor >= 0 { Darwin.close(state.descriptor) }
    }

    /// Waits for the handshake. In TLS 1.3 the phone checks our certificate after that, so its
    /// refusal arrives with the first `read`.
    func connect() throws(LinkFailure) {
        let address = try SocketAddress(endpoint)
        let descriptor = try address.makeSocket()
        let error = state.withLock { state -> Int32 in
            state.descriptor = descriptor
            // Under the lock, because `close` can only end a connection that has begun.
            return state.closed ? ECANCELED : address.connect(descriptor)
        }
        try check(error == EINPROGRESS ? SocketAddress.finishConnecting(descriptor) : error)

        var problem = mirror_tls_error()
        let (key, mine, phone) = ([UInt8](credentials.key), [UInt8](credentials.certificate), [UInt8](credentials.phoneCertificate))
        let tls = mirror_tls_new(descriptor, key, key.count, mine, mine.count, phone, phone.count, &problem)
        guard let tls else { throw .badMacIdentity(problem.message) }
        state.withLockUnchecked { $0.tls = tls }
        if mirror_tls_handshake(tls, &problem) != 0 { throw failure(problem, tls, waitingFor: "a handshake") }
    }

    /// Waits for `count` bytes. Fewer when the phone ended the stream, and none after that.
    func read(_ count: Int, waitingFor: @autoclosure () -> String) throws(LinkFailure) -> Data {
        guard let tls = open, count > 0 else { throw .cancelled }
        // A header fits into the `Data` value itself, without memory of its own.
        let isSmall = count <= 14
        var small: (UInt64, UInt64) = (0, 0)
        let memory = isSmall ? nil : malloc(count)
        guard isSmall || memory != nil else { throw .unreachable("no memory for \(count) bytes") }
        var problem = mirror_tls_error()
        let have = withUnsafeMutableBytes(of: &small) { small in
            (memory ?? small.baseAddress).map { mirror_tls_read(tls, $0.assumingMemoryBound(to: UInt8.self), count, &problem) } ?? 0
        }
        guard have > 0 else {
            free(memory)
            if have == 0, !isClosed { return Data() }
            throw failure(problem, tls, waitingFor: waitingFor())
        }
        guard let memory else { return withUnsafeBytes(of: small) { Data($0.prefix(have)) } }
        return Data(bytesNoCopy: memory, count: have, deallocator: .free)
    }

    /// Queues `bytes` behind everything sent before. A connection that is gone takes them without a
    /// word: `read` reports it.
    func send(_ bytes: Data) throws(LinkFailure) { try send(bytes, waits: false) }

    private func send(_ bytes: Data, waits: Bool) throws(LinkFailure) {
        guard let tls = open else { return }
        var problem = mirror_tls_error()
        let result = bytes.withUnsafeBytes { bytes in
            bytes.bindMemory(to: UInt8.self).baseAddress.map { mirror_tls_write(tls, $0, bytes.count, &problem) } ?? 0
        }
        switch Int(result) {
        case MIRROR_TLS_PENDING where waits:
            flush()
        case MIRROR_TLS_PENDING:
            sending.async { [self] in flush() }
        case MIRROR_TLS_QUEUE_FULL:
            close()
            throw .sendQueueFull(Self.sendLimit)
        default:
            break
        }
    }

    /// Like `send`, but waits until the network has taken the bytes, so a file never fills the memory. For one
    /// thread at a time that may wait. `each` runs before each part with the size of the last one.
    func sendAll(_ bytes: Data, each: (Int) -> Void) throws(LinkFailure) {
        var rest = bytes[...]
        var last = 0
        while !rest.isEmpty, !isClosed {
            each(last)
            let part = rest.prefix(Self.part)
            try send(part, waits: true)
            last = part.count
            rest = rest.dropFirst(part.count)
        }
        each(last)
    }

    /// Ends every wait. Drops what was not sent yet.
    func close() {
        let ended = state.withLockUnchecked { state -> State? in
            guard !state.closed else { return nil }
            state.closed = true
            return state
        }
        guard let ended else { return }
        if let tls = ended.tls { mirror_tls_say_goodbye(tls) }
        if ended.descriptor >= 0 { shutdown(ended.descriptor, SHUT_RDWR) }
    }

    /// Closes after everything queued has left, or after a second when the network takes nothing.
    func finish() {
        sending.async { [self] in
            if let tls = open { mirror_tls_say_goodbye(tls) }
            flush()
            // The phone reads to the end and closes its side.
            let descriptor = state.withLockUnchecked { $0.closed ? -1 : $0.descriptor }
            if descriptor >= 0 { shutdown(descriptor, SHUT_WR) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [self] in close() }
    }

    /// Waits until everything has left, or `close` ends the wait.
    private func flush() {
        guard let tls = open else { return }
        var ignored = mirror_tls_error()
        _ = mirror_tls_flush(tls, &ignored)
    }

    private var isClosed: Bool { state.withLockUnchecked { $0.closed } }
    private var open: OpaquePointer? { state.withLockUnchecked { $0.closed ? nil : $0.tls } }

    // Errors

    private func check(_ error: Int32) throws(LinkFailure) {
        switch error {
        case _ where isClosed: throw .cancelled
        case 0: return
        case ECONNREFUSED: throw .refused("\(endpoint)")
        default: throw .unreachable("\(endpoint): \(String(cString: strerror(error)))")
        }
    }

    /// The alerts of RFC 8446 that a server sends about the client's certificate: handshake_failure,
    /// bad, unsupported, revoked, expired and unknown certificate, unknown_ca, access_denied,
    /// decrypt_error, certificate_required.
    private static let certificateAlerts: Set<Int32> = [40, 42, 43, 44, 45, 46, 48, 49, 51, 116]

    private func failure(_ problem: mirror_tls_error, _ tls: OpaquePointer, waitingFor: String) -> LinkFailure {
        if isClosed { return .cancelled }
        switch Int(problem.code) {
        case MIRROR_TLS_CLOSED:
            return .closed(waitingFor: waitingFor)
        case MIRROR_TLS_WRONG_CERTIFICATE:
            var actual = [UInt8](repeating: 0, count: mirror_tls_peer(tls, nil, 0))
            _ = mirror_tls_peer(tls, &actual, actual.count)
            return .wrongPhoneCertificate(
                expected: shortFingerprint(credentials.phoneCertificate), actual: shortFingerprint(Data(actual)))
        case MIRROR_TLS_ALERT where Self.certificateAlerts.contains(problem.detail):
            return .macCertificateRefused(alert: problem.detail)
        case MIRROR_TLS_IO:
            return .unreachable("\(endpoint): \(problem.message)")
        default:
            return .tls(problem.message)
        }
    }
}

extension mirror_tls_error {
    fileprivate var message: String {
        withUnsafeBytes(of: text) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
