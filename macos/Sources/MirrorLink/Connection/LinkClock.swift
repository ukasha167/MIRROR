import Foundation

/// The time for every wait and timeout of the link. Tests replace it and move it by hand.
public protocol LinkClock: Sendable {
    /// Time since a fixed moment. It never goes back, and it goes on while the Mac sleeps.
    var now: Duration { get }
    /// Throws `CancellationError` when the task is cancelled.
    func sleep(until: Duration) async throws
}

extension LinkClock {
    func sleep(for time: Duration) async throws {
        try await sleep(until: now + time)
    }
}

public struct SystemLinkClock: LinkClock {
    private static let start = ContinuousClock.now

    public init() {}

    public var now: Duration { Self.start.duration(to: .now) }

    public func sleep(until time: Duration) async throws {
        try await Task.sleep(until: Self.start.advanced(by: time), clock: .continuous)
    }
}

/// Runs `work` and gives up with `failure` after `limit`. `work` has to end soon when it is
/// cancelled, because this function returns only after it did.
public func withDeadline<Value: Sendable>(
    _ limit: Duration, _ clock: any LinkClock, else failure: LinkFailure,
    _ work: @escaping @Sendable () async throws -> Value
) async throws -> Value {
    let deadline = clock.now + limit
    return try await withThrowingTaskGroup(of: Value.self) { group in
        group.addTask { try await work() }
        group.addTask {
            try await clock.sleep(until: deadline)
            throw failure
        }
        defer { group.cancelAll() }
        guard let value = try await group.next() else { throw CancellationError() }
        return value
    }
}
