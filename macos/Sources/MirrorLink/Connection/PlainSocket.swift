import Foundation
import Network
import os

/// A socket without TLS to a server on this Mac: bytes in, bytes out, and one error type.
///
/// A connection that has to wait counts as failed. Network framework would try again by itself.
final class PlainSocket: Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "dev.mirror.socket", qos: .userInitiated)
    private let unsent = OSAllocatedUnfairLock(initialState: 0)

    init(_ endpoint: NWEndpoint) {
        connection = NWConnection(to: endpoint, using: .tcp)
    }

    deinit {
        connection.cancel()
    }

    func connect() async throws(LinkFailure) {
        let (states, feed) = AsyncStream<Result<Void, LinkFailure>>.makeStream(bufferingPolicy: .bufferingOldest(1))
        connection.stateUpdateHandler = { [connection] state in
            switch state {
            case .ready:
                feed.yield(.success(()))
            case .waiting(let error), .failed(let error):
                feed.yield(.failure(Self.failure(error, connection.endpoint, waitingFor: "a connection")))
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

    /// Returns when `least` bytes are here, or fewer when the connection ends. Nil when the server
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
                        done.resume(returning: .failure(Self.failure(error, connection.endpoint, waitingFor: waitingFor())))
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
        guard waiting <= TLSSocket.sendLimit else {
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

    private static func failure(_ error: NWError, _ endpoint: NWEndpoint, waitingFor: String) -> LinkFailure {
        switch error {
        case .posix(.ECONNREFUSED): .refused("\(endpoint)")
        case .posix(.ECONNRESET), .posix(.EPIPE), .posix(.ENOTCONN): .closed(waitingFor: waitingFor)
        case .posix(.ECANCELED): .cancelled
        default: .unreachable("\(endpoint): \(error.localizedDescription)")
        }
    }
}
