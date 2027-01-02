import Foundation
import MirrorRenderer

/// Two fingers on the trackpad, as they moved: what `scroll-check` plays. It holds times and distances only.
///
/// As a file, one step per line, tab separated: seconds since the start, `began`, `changed`, `ended`, `cancelled` or `rest`,
/// points sideways, points down. Lines that start with # are comments.
struct ScrollGesture: Equatable, Sendable {
    enum Phase: String, Sendable {
        case began, changed, ended, cancelled
        /// Fingers lie on the trackpad and have not moved. They stop a list that still moves.
        case rest
    }

    struct Step: Equatable, Sendable {
        var time: Double
        var phase: Phase
        var dx = 0.0
        var dy = 0.0
    }

    var steps: [Step]

    var length: Double { steps.last?.time ?? 0 }

    /// The fingers' way down in points, after each step.
    var path: [(time: Double, place: Double)] {
        var place = 0.0
        return steps.map { place += $0.dy; return ($0.time, place) }
    }

    /// From the fingers' touch to their release.
    var drags: [ClosedRange<Double>] {
        var drags: [ClosedRange<Double>] = []
        var start: Double?
        for step in steps {
            switch step.phase {
            case .began: start = step.time
            case .changed: break
            case .ended, .cancelled, .rest:
                if let begin = start { drags.append(begin...step.time) }
                start = nil
            }
        }
        return drags
    }

    // MARK: - File

    init(steps: [Step]) { self.steps = steps }

    init(text: String) throws {
        steps = []
        for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where !line.isEmpty && !line.hasPrefix("#") {
            let parts = line.split(separator: "\t").map(String.init)
            guard parts.count == 4, let time = Double(parts[0]), let phase = Phase(rawValue: parts[1]), let dx = Double(parts[2]),
                  let dy = Double(parts[3]), [time, dx, dy].allSatisfy({ $0.isFinite }), time >= steps.last?.time ?? 0, time <= 600 else {
                throw CheckFailure("line \(number + 1) is \"\(line)\". Expected seconds, a phase, points sideways and points down, with a tab between them")
            }
            steps.append(Step(time: time, phase: phase, dx: dx, dy: dy))
        }
        guard !steps.isEmpty else { throw CheckFailure("the file holds no gesture") }
    }

    var text: String {
        steps.map { String(format: "%.5f\t%@\t%.3f\t%.3f\n", $0.time, $0.phase.rawValue, $0.dx, $0.dy) }.joined()
    }

    // MARK: - Made ones

    /// A hand as I would expect it: slow reading, fast reading, flings both ways, and turns without a release. 25 s.
    static let usual: ScrollGesture = {
        var made = Maker()
        for sign in [-1.0, 1] {
            // Points per second over the time of the drag, 0 to 1.
            made.drag(2.0) { sign * (110 + 50 * sin($0 * 9)) }
            made.pause(0.5)
            made.drag(1.5) { sign * (420 + 180 * sin($0 * 8)) }
            made.pause(0.9)
            made.drag(0.25) { sign * (500 + 900 * $0) }
            made.pause(1.6)
            made.drag(0.2) { sign * (900 + 900 * $0) }
            made.pause(1.8)
            made.drag(2.4) { sign * 500 * sin($0 * 2 * .pi * 2) }
            made.pause(0.8)
        }
        return ScrollGesture(steps: made.steps)
    }()

    /// The same speed all the way, back and forth. `input swipe` on the phone can do that too.
    static let steady: ScrollGesture = {
        var made = Maker()
        for sign in [-1.0, 1, -1, 1] {
            made.drag(Self.steadyTime) { _ in sign * Self.steadySpeed }
            made.pause(1)
        }
        return ScrollGesture(steps: made.steps)
    }()
    static let steadyTime = 1.5, steadySpeed = 250.0

    /// Only every `gap` seconds the Mac gets what the fingers did, all at once. A fault that `scroll-check` has to find.
    func lumped(every gap: Double) -> ScrollGesture {
        ScrollGesture(steps: steps.map { step in
            var late = step
            late.time = (step.time / gap).rounded(.up) * gap
            return late
        })
    }

    /// The same once more after a pause. One time through is too little: the phone does not draw each the same.
    var twice: ScrollGesture { ScrollGesture(steps: steps + later(by: length + 1.5).steps) }

    func later(by time: Double) -> ScrollGesture {
        ScrollGesture(steps: steps.map { step in
            var late = step
            late.time += time
            return late
        })
    }

    /// Writes steps as a trackpad sends them: about every 8 ms, never exactly, in whole points.
    private struct Maker {
        var steps: [Step] = []
        private var now = 0.1
        private var random = UInt64(7)

        mutating func drag(_ length: Double, _ speed: (Double) -> Double) {
            steps.append(Step(time: now, phase: .began))
            let start = now
            var (wanted, sent) = (0.0, 0.0)
            while now - start < length {
                let gap = 0.008 + jitter()
                wanted += speed((now - start) / length) * gap
                now += gap
                let whole = (wanted - sent).rounded()
                sent += whole
                if whole != 0 { steps.append(Step(time: now, phase: .changed, dy: whole)) }
            }
            now += 0.004
            steps.append(Step(time: now, phase: .ended))
        }

        mutating func pause(_ length: Double) { now += length }

        /// Up to 1 ms either way.
        private mutating func jitter() -> Double {
            random = random &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (Double(random >> 33) / Double(1 << 31) - 0.5) * 0.002
        }
    }
}
