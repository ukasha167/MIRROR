import Foundation

/// Input that waits while the session changes its path. When the phone takes too long, the oldest
/// input goes first: the end of a gesture matters more than its start.
struct HeldInput: Sendable {
    static let byteLimit = 256 * 1024
    static let ageLimit = Duration.seconds(3)

    private var messages: [(time: Duration, data: Data)] = []
    private var bytes = 0

    mutating func add(_ message: Data, now: Duration) {
        messages.append((now, message))
        bytes += message.count
        trim(now: now)
    }

    /// Everything that is still worth sending, in the order it was added.
    mutating func take(now: Duration) -> [Data] {
        trim(now: now)
        defer { self = HeldInput() }
        return messages.map(\.data)
    }

    private mutating func trim(now: Duration) {
        var old = 0
        while old < messages.count, bytes > Self.byteLimit || messages[old].time + Self.ageLimit < now {
            bytes -= messages[old].data.count
            old += 1
        }
        messages.removeFirst(old)
    }
}
