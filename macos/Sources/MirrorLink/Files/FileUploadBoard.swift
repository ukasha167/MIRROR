import Foundation
import os

/// The `FileUpload` that the reading and the sending side of one connection share. For one
/// connection only: cancelling its tasks ends the wake-ups.
final class FileUploadBoard: Sendable {
    private struct State {
        var upload: FileUpload
        var lastSign: Duration
    }

    private let state: OSAllocatedUnfairLock<State>
    private let clock: any LinkClock
    private let wakeUps: AsyncStream<Void>
    private let wake: AsyncStream<Void>.Continuation

    init(_ upload: FileUpload, clock: any LinkClock) {
        self.clock = clock
        state = OSAllocatedUnfairLock(initialState: State(upload: upload, lastSign: clock.now))
        (wakeUps, wake) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    var upload: FileUpload { state.withLock { $0.upload } }

    func edit<Value: Sendable>(_ change: @Sendable (inout FileUpload) throws -> Value) rethrows -> Value {
        let value = try state.withLock { try change(&$0.upload) }
        wake.yield()
        return value
    }

    /// Waits until there is something to do. For one task.
    func step() async throws -> FileUpload.Step {
        try await wait { try $0.next() }
    }

    func opened() async throws -> TransferOpened {
        try await wait { $0.opened }
    }

    private func wait<Value: Sendable>(for find: @Sendable (inout FileUpload) throws -> Value?) async throws -> Value {
        while true {
            if let value = try state.withLock({ try find(&$0.upload) }) { return value }
            var signals = wakeUps.makeAsyncIterator()
            guard await signals.next() != nil else { throw CancellationError() }
            try Task.checkCancellation()
        }
    }

    // Silence

    /// The phone sent something, or its network took bytes.
    func noteSign() {
        let now = clock.now
        state.withLock { $0.lastSign = now }
    }

    /// Returns after the phone was silent for too long.
    func silence() async throws -> Duration {
        while true {
            let (end, limit) = state.withLock { ($0.lastSign + $0.upload.patience, $0.upload.patience) }
            if end <= clock.now { return limit }
            try await clock.sleep(until: end)
        }
    }
}
