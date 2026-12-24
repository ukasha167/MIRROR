import Foundation
import Network
import os

/// The socket below a `LinkConnection`: bytes in, bytes out, and one error type. The adb server's
/// socket uses it too, without TLS.
///
/// A connection that has to wait counts as failed. Network framework would try again by itself,
/// and only `PhoneLink` may decide that.
final class LinkSocket: Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    /// Runs a task on the queue where the bytes arrive. A task that reads there goes on in the same
    /// thread. Anywhere else each read wakes another thread, which costs more than the decryption.
    let executor: QueueExecutor
    private let refusal: OSAllocatedUnfairLock<LinkFailure?>
    private let unsent = OSAllocatedUnfairLock(initialState: 0)

    init(plain endpoint: NWEndpoint) {
        queue = Self.makeQueue()
        executor = QueueExecutor(queue)
        refusal = OSAllocatedUnfairLock(initialState: nil)
        connection = NWConnection(to: endpoint, using: .tcp)
    }

    init(_ path: LinkPath, credentials: LinkCredentials) {
        queue = Self.makeQueue()
        executor = QueueExecutor(queue)
        refusal = OSAllocatedUnfairLock(initialState: nil)
        connection = NWConnection(to: path.endpoint, using: LinkTLS.parameters(
            identity: credentials.identity, peer: credentials.phoneCertificate, queue: queue, refused: refusal
        ))
    }

    deinit {
        connection.cancel()
    }

    private static func makeQueue() -> DispatchQueue { DispatchQueue(label: "dev.mirror.link", qos: .userInteractive) }

    /// Returns after the handshake. In TLS 1.3 the phone checks our certificate after that, so its
    /// refusal arrives with the first `receive`.
    func connect() async throws(LinkFailure) {
        let (states, feed) = AsyncStream<Result<Void, LinkFailure>>.makeStream(bufferingPolicy: .bufferingOldest(1))
        connection.stateUpdateHandler = { [connection, refusal] state in
            switch state {
            case .ready:
                feed.yield(.success(()))
            case .waiting(let error), .failed(let error):
                let denied = connection.currentPath?.unsatisfiedReason == .localNetworkDenied
                feed.yield(.failure(refusal.withLock { $0 } ?? (denied ? .localNetworkDenied
                    : LinkTLS.failure(error, endpoint: connection.endpoint, waitingFor: "a handshake"))))
            case .cancelled:
                feed.finish()
            default:
                break
            }
        }
        connection.start(queue: queue)
        for await state in states {
            // The handler holds the connection, and the connection holds the handler.
            connection.stateUpdateHandler = nil
            return try state.get()
        }
        connection.stateUpdateHandler = nil
        close()
        throw .cancelled
    }

    /// Returns when `least` bytes are here, or fewer when the connection ends. Nil when the phone
    /// closed its side. Cancelling the task closes the connection.
    func receive(
        atLeast least: Int = 1, atMost size: Int, waitingFor: @autoclosure @escaping @Sendable () -> String
    ) async throws(LinkFailure) -> Data? {
        let result: Result<Data?, LinkFailure> = await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                connection.receive(minimumIncompleteLength: least, maximumLength: size) { [connection] data, _, complete, error in
                    if let data, !data.isEmpty {
                        done.resume(returning: .success(data))
                    } else if let error {
                        done.resume(returning: .failure(
                            LinkTLS.failure(error, endpoint: connection.endpoint, waitingFor: waitingFor())
                        ))
                    } else {
                        done.resume(returning: complete ? .success(nil) : .success(Data()))
                    }
                }
            }
        } onCancel: {
            close()
        }
        return try result.get()
    }

    /// Queues `bytes` behind everything sent before.
    func send(_ bytes: Data) throws(LinkFailure) {
        let waiting = unsent.withLock { unsent in
            unsent += bytes.count
            return unsent
        }
        guard waiting <= LinkConnection.sendLimit else {
            close()
            throw .sendQueueFull(waiting)
        }
        // An error here also ends `receive`, which reports it.
        connection.send(content: bytes, completion: .contentProcessed { [unsent] _ in
            unsent.withLock { $0 -= bytes.count }
        })
    }

    /// Drops what was not sent yet.
    func close() {
        connection.cancel()
    }

    /// Closes after everything queued has left, or after a second when the network takes nothing.
    func finish() {
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [connection] _ in
            connection.cancel()
        })
        // Holds this object as well: `deinit` would drop what is still on its way.
        queue.asyncAfter(deadline: .now() + 1) { [self] in connection.cancel() }
    }

    var remoteHost: String? {
        guard case .hostPort(let host, _)? = connection.currentPath?.remoteEndpoint else { return nil }
        return "\(host)"
    }
}
