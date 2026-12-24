/// Counts what a screen with a fixed beat would show of a stream of pictures.
///
/// Each picture has two times in seconds: when it reached the Mac, and when the phone drew it (its time
/// stamp, on the phone's own clock). On each beat the screen shows the newest picture that has arrived.
/// While something moves, one beat should move the content by one beat of the phone's time.
struct FramePacing {
    struct Picture: Equatable {
        /// On the Mac's clock.
        let arrived: Double
        /// On the phone's clock.
        let drawn: Double
    }

    struct Count: Equatable {
        /// Beats while something moved.
        var beats = 0
        /// Beats that showed the picture of the beat before once more.
        var repeated = 0
        /// Beats that jumped over content: it moved on by more than 1.5 beats.
        var jumped = 0

        /// Percent of the beats that were not smooth.
        var bad: Double { beats == 0 ? 0 : Double(repeated + jumped) * 100 / Double(beats) }
    }

    /// Between two pictures further apart than this, nothing moved.
    static let rest = 0.1

    /// In the order of their arrival.
    let pictures: [Picture]
    /// Length of one beat of the Mac's screen.
    let beat: Double

    /// Runs of pictures without a rest between them.
    private var moves: [ArraySlice<Picture>] {
        var moves: [ArraySlice<Picture>] = []
        var start = 0
        for index in pictures.indices.dropFirst() where pictures[index].drawn - pictures[index - 1].drawn > Self.rest {
            moves.append(pictures[start..<index])
            start = index
        }
        if start < pictures.count { moves.append(pictures[start...]) }
        return moves.filter { $0.count > 1 }
    }

    /// The screen's beat and the pictures have no common start, so this counts for `phases` starts, evenly
    /// spread over one beat, and adds them up.
    ///
    /// `hold`: nil shows a picture as soon as it is there. Otherwise a picture waits until this long after the
    /// earliest time it could have arrived, which evens out a connection that delivers unevenly.
    func count(phases: Int = 8, hold: Double? = nil) -> Count {
        var count = Count()
        // The fastest delivery of all. The two clocks differ by an unknown amount, and it contains that too.
        let fastest = pictures.map { $0.arrived - $0.drawn }.min() ?? 0
        for move in moves {
            let times = move.map { picture in
                guard let hold else { return picture.arrived }
                return max(picture.arrived, picture.drawn + fastest + hold)
            }
            guard let first = times.first, let last = times.last else { continue }
            for phase in 0..<phases {
                // Half a step off, so that no beat falls exactly on a picture of an even stream.
                var time = first + beat * (Double(phase) + 0.5) / Double(phases)
                var next = 0
                var shown: Double?
                while time <= last {
                    var newest = shown
                    while next < times.count, times[next] <= time {
                        newest = move[move.startIndex + next].drawn
                        next += 1
                    }
                    if let shown, let newest {
                        count.beats += 1
                        if newest - shown < beat / 2 { count.repeated += 1 } else if newest - shown > beat * 1.5 { count.jumped += 1 }
                    }
                    shown = newest
                    time += beat
                }
            }
        }
        return count
    }

    /// The same screen with a short queue: each beat shows the next picture instead of the newest one, so two
    /// that arrive together both get their beat. It starts to show one beat after the first arrival. When more
    /// than `limit` wait, the oldest is dropped. Here `jumped` counts the dropped pictures.
    func countQueue(limit: Int, phases: Int = 8) -> (count: Count, wait: Double) {
        var count = Count()
        var (waited, shown) = (0.0, 0)
        for move in moves {
            for phase in 0..<phases {
                var time = move[move.startIndex].arrived + beat * (1 + (Double(phase) + 0.5) / Double(phases))
                var next = move.startIndex
                var queue: [Double] = []
                while next < move.endIndex || !queue.isEmpty {
                    while next < move.endIndex, move[next].arrived <= time {
                        queue.append(move[next].arrived)
                        next += 1
                    }
                    while queue.count > limit {
                        queue.removeFirst()
                        count.jumped += 1
                    }
                    count.beats += 1
                    if queue.isEmpty {
                        count.repeated += 1
                    } else {
                        waited += time - queue.removeFirst()
                        shown += 1
                    }
                    time += beat
                }
            }
        }
        return (count, shown == 0 ? 0 : waited / Double(shown))
    }

    /// Percent of the pictures that the phone itself drew more than 1.5 beats after the one before. No Mac
    /// can repair those.
    var lateOnPhone: Double {
        let steps = moves.flatMap { move in zip(move, move.dropFirst()).map { $1.drawn - $0.drawn } }
        guard !steps.isEmpty else { return 0 }
        return Double(steps.count { $0 > beat * 1.5 }) * 100 / Double(steps.count)
    }

    /// Pictures per second while something moved.
    var rate: Double {
        let time = moves.reduce(0) { $0 + ($1.last?.drawn ?? 0) - ($1.first?.drawn ?? 0) }
        return time == 0 ? 0 : Double(moves.reduce(0) { $0 + $1.count - 1 }) / time
    }
}
