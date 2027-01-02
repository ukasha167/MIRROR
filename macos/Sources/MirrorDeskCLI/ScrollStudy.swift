import Foundation

/// Works out how evenly a list moved, from what was played and what was shown. Places are in pixels of the phone, down is positive.
///
/// The fingers move evenly. Every later stage shows that movement once per frame, and may take a step that is too long or too short:
/// the Mac, which sends steps at its own times, the phone, which draws them, and the Mac's queue, which shows the pictures.
struct ScrollStudy {
    struct Picture: Sendable {
        /// When the phone drew it, on the phone's clock.
        var drawn: Double
        /// When it reached the Mac, decoded, on the Mac's clock.
        var arrived: Double
        /// How far the content moved since the picture before. Nil: not known.
        var moved: Int?
    }

    struct Shown: Sendable {
        /// On the Mac's clock.
        var time: Double
        /// Index of the picture.
        var picture: Int
    }

    struct Evenness: Equatable {
        /// Steps that were looked at.
        var steps = 0
        /// Those that differ from their neighbours by more than a quarter and more than 2 pixels.
        var uneven = 0
        /// The sum of these differences, and of the steps themselves, in pixels.
        var wobble = 0.0
        var way = 0.0

        var share: Double { steps == 0 ? 0 : Double(uneven) * 100 / Double(steps) }
        /// Percent of the movement that goes wrong.
        var wobbleShare: Double { way == 0 ? 0 : wobble * 100 / way }

        static func + (a: Evenness, b: Evenness) -> Evenness {
            Evenness(steps: a.steps + b.steps, uneven: a.uneven + b.uneven, wobble: a.wobble + b.wobble, way: a.way + b.way)
        }
    }

    /// This many frames without movement are a rest.
    private static let rest = 6
    private static let leastOff = 2.0, leastPart = 0.25

    /// What the fingers did, and what the Mac sent of it. Times on the Mac's clock.
    let hand: ScrollGesture
    let sent: ScrollGesture
    /// Pixels of the phone for each point of the Mac.
    let scale: Double
    let pictures: [Picture]
    let shown: [Shown]
    /// One refresh of the Mac's screen, and one frame of the phone.
    var beat = 1.0 / 60
    var frame = 1.0 / 60

    // MARK: - Steps

    /// Nil: the step is not known.
    static func evenness(_ steps: [Double?]) -> Evenness {
        var result = Evenness()
        var run: [Double] = []
        func look() {
            // A start and an end are no fault.
            let moving = Array(run.drop { $0 == 0 }.reversed().drop { $0 == 0 }.reversed())
            guard moving.count > 2 else { return }
            for index in 1..<(moving.count - 1) {
                let middle = (moving[index - 1] + moving[index + 1]) / 2
                let off = abs(moving[index] - middle)
                result.steps += 1
                result.way += abs(moving[index])
                // Content moves in whole pixels, so one pixel off is nothing.
                result.wobble += max(0, off - 1)
                if off > leastOff, off > leastPart * abs(middle) { result.uneven += 1 }
            }
        }
        var still = 0
        for step in steps {
            guard let step else {
                look()
                (run, still) = ([], 0)
                continue
            }
            still = step == 0 ? still + 1 : 0
            run.append(step)
            if still >= rest {
                look()
                (run, still) = ([], 0)
            }
        }
        look()
        return result
    }

    /// Where the fingers had the content at `time`, in pixels. `held`: only what the Mac had sent by then.
    private func finger(_ path: [(time: Double, place: Double)], _ time: Double, held: Bool) -> Double {
        var (low, high) = (0, path.count)
        while low < high {
            let middle = (low + high) / 2
            if path[middle].time <= time { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return 0 }
        let last = path[low - 1]
        guard !held, low < path.count else { return last.place * scale }
        let next = path[low]
        // Nothing moved between two drags.
        guard next.time - last.time < 0.1 else { return last.place * scale }
        return (last.place + (next.place - last.place) * (time - last.time) / (next.time - last.time)) * scale
    }

    /// The fingers themselves, or what the Mac had sent of them, looked at once per frame of the phone.
    func fingers(held: Bool, phases: Int = 8) -> Evenness {
        let path = held ? sent.path : hand.path
        return hand.drags.reduce(Evenness()) { sum, drag in
            (0..<phases).reduce(sum) { sum, phase in
                let start = drag.lowerBound + frame * Double(phase) / Double(phases)
                let places = stride(from: start, through: drag.upperBound, by: frame).map { finger(path, $0, held: held) }
                return sum + Self.evenness(zip(places, places.dropFirst()).map { $1 - $0 })
            }
        }
    }

    /// Each picture as long after the last one as the phone drew it. `isDrag` nil: all of the movement.
    func drawn(isDrag: Bool? = nil, lag: Double = 0) -> Evenness {
        var steps: [Double?] = []
        for index in pictures.indices.dropFirst() {
            let picture = pictures[index]
            guard includes(picture.arrived, isDrag, lag) else {
                steps.append(nil)
                continue
            }
            let frames = Int(((picture.drawn - pictures[index - 1].drawn) / frame).rounded())
            steps += Array(repeating: 0, count: min(max(frames - 1, 0), Self.rest))
            steps.append(picture.moved.map(Double.init))
        }
        return Self.evenness(steps)
    }

    /// The same on the Mac's screen, refresh by refresh.
    func onScreen(isDrag: Bool? = nil, lag: Double = 0) -> Evenness {
        var steps: [Double?] = []
        for (last, next) in zip(shown, shown.dropFirst()) {
            guard includes(next.time, isDrag, lag), next.picture > last.picture else {
                steps.append(nil)
                continue
            }
            let beats = Int(((next.time - last.time) / beat).rounded())
            steps += Array(repeating: 0, count: min(max(beats - 1, 0), Self.rest))
            steps.append(moved(from: last.picture, to: next.picture))
        }
        return Self.evenness(steps)
    }

    private func moved(from: Int, to: Int) -> Double? {
        var sum = 0
        for picture in pictures[(from + 1)...to] {
            guard let moved = picture.moved else { return nil }
            sum += moved
        }
        return Double(sum)
    }

    /// While the fingers were down, or while the phone's own fling went on.
    private func includes(_ time: Double, _ isDrag: Bool?, _ lag: Double) -> Bool {
        guard let isDrag else { return true }
        return hand.drags.contains { $0.contains(time - lag) } == isDrag
    }

    // MARK: - Lag

    /// Seconds from the fingers to the content on the screen: the delay at which the two ways fit best. Nil when they fit nowhere.
    func lag() -> Double? {
        let path = hand.path
        var screen: [(time: Double, place: Double)] = []
        var place = 0.0
        for (last, next) in zip(shown, shown.dropFirst()) where next.picture > last.picture {
            place += moved(from: last.picture, to: next.picture) ?? 0
            screen.append((next.time, place))
        }
        guard screen.count > 10 else { return nil }
        // For each drag: what the delays cost there. A drag at the end of the list does not fit at any delay.
        let delays = stride(from: 0, through: 0.4, by: 0.001).map { $0 }
        var total = [Double](repeating: 0, count: delays.count)
        var used = 0
        for drag in hand.drags where drag.upperBound - drag.lowerBound > 0.5 {
            let times = stride(from: drag.lowerBound + 0.15, to: drag.upperBound, by: 1.0 / 120).map { $0 }
            let fingers = times.map { finger(path, $0, held: false) }
            let costs = delays.map { delay in
                Self.spread(zip(times, fingers).map { time, finger in Self.place(screen, time + delay) - finger })
            }
            guard let least = costs.min(), least < Self.spread(fingers) * 0.02 else { continue }
            used += 1
            for index in total.indices { total[index] += costs[index] }
        }
        guard used > 0, let best = total.indices.min(by: { total[$0] < total[$1] }) else { return nil }
        return delays[best]
    }

    /// The content stays where it is until the next picture.
    private static func place(_ path: [(time: Double, place: Double)], _ time: Double) -> Double {
        var (low, high) = (0, path.count)
        while low < high {
            let middle = (low + high) / 2
            if path[middle].time <= time { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? 0 : path[low - 1].place
    }

    private static func spread(_ values: [Double]) -> Double {
        let mean = values.reduce(0, +) / Double(max(values.count, 1))
        return values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(max(values.count, 1))
    }
}
