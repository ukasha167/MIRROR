import Foundation

/// Chooses the video bit rate from what the phone reports once a second.
///
/// A queue that grows on the phone means that the network carries less than the encoder makes. The
/// target then falls at once. It rises by a tenth only after three good reports in a row, because
/// each step too far costs the user a visible stall.
struct BitRateControl: Equatable, Sendable {
    static let lowest: UInt32 = 2_000_000
    static let highest: UInt32 = 24_000_000
    private static let goodReportsToRise = 3

    private(set) var target: UInt32
    /// The target is as low as it goes and the network is still too slow.
    private(set) var isStarved = false
    private var goodReports = 0
    private var droppedFrames: UInt32 = 0
    /// The round trip of an empty network.
    private var baseline: Duration?

    init(target: UInt32) {
        self.target = min(max(target, Self.lowest), Self.highest)
    }

    private enum Verdict { case good, unsure, slow, stalled }

    /// The state after one report. `roundTrip` is the latest one, or nil when none is known.
    func next(_ report: LinkReport, roundTrip: Duration?) -> BitRateControl {
        var next = self
        next.droppedFrames = report.droppedFrames
        if let roundTrip {
            // Follows a fall at once and a rise slowly, so a new network finds its own level.
            next.baseline = baseline.map { min(roundTrip, $0 + $0 / 50 + .microseconds(100)) } ?? roundTrip
        }
        let verdict = verdict(report, roundTrip: roundTrip)
        next.goodReports = verdict == .good ? goodReports + 1 : 0
        switch verdict {
        case .stalled: next.target = target / 2
        case .slow: next.target = target / 4 * 3
        case .good where next.goodReports >= Self.goodReportsToRise:
            next.target = target + target / 10
            next.goodReports = 0
        case .good, .unsure: break
        }
        next.target = min(max(next.target, Self.lowest), Self.highest)
        next.isStarved = target == Self.lowest && (verdict == .slow || verdict == .stalled)
        return next
    }

    /// The state for another network. Its round trip and its count of dropped frames start again.
    func onNewPath() -> BitRateControl {
        BitRateControl(target: target)
    }

    private func verdict(_ report: LinkReport, roundTrip: Duration?) -> Verdict {
        // Time the queue needs at the current rate, for a queue of few but large frames.
        let drainMs = UInt64(report.queuedBytes) * 8 * 1000 / UInt64(target)
        let queueMs = max(UInt64(report.oldestQueuedMs), drainMs)
        let extraTrip = roundTrip.flatMap { trip in baseline.map { trip - $0 } } ?? .zero
        if report.droppedFrames > droppedFrames || queueMs >= 250 { return .stalled }
        if queueMs >= 100 || extraTrip >= .milliseconds(150) { return .slow }
        if queueMs >= 40 || extraTrip >= .milliseconds(50) { return .unsure }
        return .good
    }
}
