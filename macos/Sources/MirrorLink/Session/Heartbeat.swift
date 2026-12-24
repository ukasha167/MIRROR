import Foundation

/// How well the phone answers. The order is from good to bad.
enum LinkHealth: Int, Comparable, Sendable {
    case good, late, lost

    static func < (a: LinkHealth, b: LinkHealth) -> Bool { a.rawValue < b.rawValue }
}

/// Decides when to ping and what silence means. It holds no timer: the owner sleeps until
/// `nextStep` and then calls `step`.
struct Heartbeat: Sendable {
    static let interval = Duration.milliseconds(500)
    /// From the first ping without an answer.
    static let lateAfter = Duration.milliseconds(700)
    /// From the last message of any kind.
    static let lostAfter = Duration.seconds(2)

    private(set) var health = LinkHealth.good
    private var lastHeard: Duration
    private var nextPing: Duration
    /// When the first ping after `lastHeard` left.
    private var unanswered: Duration?
    private var sequence: UInt32 = 0

    init(now: Duration) {
        lastHeard = now
        nextPing = now
    }

    var nextStep: Duration {
        switch health {
        case .good: min(nextPing, lastHeard + Self.lostAfter, unanswered.map { $0 + Self.lateAfter } ?? nextPing)
        case .late: min(nextPing, lastHeard + Self.lostAfter)
        case .lost: nextPing
        }
    }

    /// Updates `health` and returns the ping that is due, if any.
    mutating func step(now: Duration) -> Ping? {
        if now >= lastHeard + Self.lostAfter {
            health = .lost
        } else if let unanswered, now >= unanswered + Self.lateAfter {
            health = max(health, .late)
        }
        guard now >= nextPing else { return nil }
        nextPing = now + Self.interval
        unanswered = unanswered ?? now
        return extraPing(now: now)
    }

    /// A ping between two others. Its silence says nothing about health.
    mutating func extraPing(now: Duration) -> Ping {
        sequence &+= 1
        return Ping(sequence: sequence, macTimeUs: Self.microseconds(now))
    }

    /// Call this for every message from the phone, on any channel.
    mutating func heard(now: Duration) {
        lastHeard = now
        unanswered = nil
        health = .good
    }

    /// Picture or sound arrived at `time`, which may be a moment ago.
    mutating func heardMedia(at time: Duration) {
        guard time > lastHeard else { return }
        lastHeard = time
        if let unanswered, time < unanswered { return }
        unanswered = nil
        health = .good
    }

    /// The connection is gone, so waiting for silence is pointless.
    mutating func connectionLost() {
        health = .lost
    }

    /// Nil when `pong` answers no ping of ours.
    func roundTrip(_ pong: Pong, now: Duration) -> Duration? {
        let sent = pong.macTimeUs, now = Self.microseconds(now)
        guard pong.sequence <= sequence, sent <= now, now - sent < 60_000_000 else { return nil }
        return .microseconds(now - sent)
    }

    private static func microseconds(_ time: Duration) -> UInt64 {
        UInt64(clamping: time.components.seconds) &* 1_000_000 &+ UInt64(clamping: time.components.attoseconds / 1_000_000_000_000)
    }
}
