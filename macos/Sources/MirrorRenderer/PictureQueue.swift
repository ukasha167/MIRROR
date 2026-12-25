/// The pictures that wait for the screen. Each refresh takes the next one, not the newest, so two that arrive
/// together both get their time on screen.
///
/// The numbers come from saved arrival times of the phone's pictures over the cable and over Wi-Fi: played on a
/// real 60 Hz screen, 1.4% and 2.9% of the refreshes were uneven. Without a queue it is 15% and 55% by calculation.
struct PictureQueue<Picture> {
    /// The most that may wait. More only adds delay.
    static var limit: Int { 5 }
    /// After this many refreshes without a picture nothing moves any more.
    static var rest: Int { 6 }
    /// The delay grows when the connection stops for a moment. When this many pictures were left over at each of
    /// `window` refreshes, one of them is dropped, so the delay gets shorter again.
    static var spare: Int { 2 }
    static var window: Int { 60 }

    struct Count: Equatable, Sendable {
        /// Pictures that got their refresh.
        var shown = 0
        /// Refreshes without a new picture while something moved.
        var repeated = 0
        var dropped = 0
    }

    private(set) var count = Count()
    private var waiting: [Picture] = []
    /// Refreshes in a row without a picture. Nil: nothing moves.
    private var empty: Int?
    /// The first picture after a rest waits for one refresh, so that the next one has time to come.
    private var isFirst = false
    private var least = Int.max
    private var seen = 0

    var isResting: Bool { empty == nil }
    var isEmpty: Bool { waiting.isEmpty }

    mutating func add(_ picture: Picture) {
        if empty == nil { (empty, isFirst, least, seen) = (0, true, .max, 0) }
        waiting.append(picture)
        if waiting.count > Self.limit { drop() }
    }

    /// The picture for this refresh. Nil: the last one stays.
    mutating func next() -> Picture? {
        guard let empty else { return nil }
        if isFirst {
            isFirst = false
            return nil
        }
        guard !waiting.isEmpty else {
            self.empty = empty + 1 < Self.rest ? empty + 1 : nil
            least = 0
            return nil
        }
        // Only now is it known that the empty refreshes were a gap and not the end.
        count.repeated += empty
        count.shown += 1
        self.empty = 0
        let picture = waiting.removeFirst()
        shorten()
        return picture
    }

    /// All that wait, in their order. The queue rests afterwards.
    mutating func takeAll() -> [Picture] {
        defer { (waiting, empty, isFirst) = ([], nil, false) }
        return waiting
    }

    private mutating func shorten() {
        (least, seen) = (min(least, waiting.count), seen + 1)
        guard seen == Self.window else { return }
        if least >= Self.spare { drop() }
        (least, seen) = (.max, 0)
    }

    private mutating func drop() {
        waiting.removeFirst()
        count.dropped += 1
    }
}
