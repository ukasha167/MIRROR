import Foundation
import Synchronization
import Testing
@testable import MirrorRenderer

/// Which picture each refresh of the screen gets.
struct PictureQueueTests {
    private typealias Queue = PictureQueue<Int>

    /// `arrivals[n]` come before refresh n.
    private func shown(_ arrivals: [[Int]]) -> (pictures: [Int?], queue: Queue) {
        var queue = Queue()
        let pictures = arrivals.map { new in
            new.forEach { queue.add($0) }
            return queue.next()
        }
        return (pictures, queue)
    }

    @Test("Two pictures that arrive together get a refresh each, and the gap before them shows nothing twice")
    func pair() {
        let (pictures, queue) = shown([[1], [2], [], [3, 4], [5], [6], []])
        #expect(pictures == [nil, 1, 2, 3, 4, 5, 6])
        #expect(queue.count == .init(shown: 6))
    }

    @Test("A longer gap repeats a picture once. From then on one more waits, so the next gap does not show")
    func gap() {
        let (pictures, queue) = shown([[1], [], [], [2, 3, 4], [5], [], [6, 7], [8]])
        #expect(pictures == [nil, 1, nil, 2, 3, 4, 5, 6])
        #expect(queue.count == .init(shown: 6, repeated: 1))
    }

    @Test("The end of a movement is no gap: nothing counts as repeated, and the refreshes can stop")
    func end() {
        var (_, queue) = shown([[1], [2], []] + Array(repeating: [], count: Queue.rest))
        #expect(queue.isResting && queue.isEmpty && queue.count == .init(shown: 2))
        queue.add(3)
        #expect(queue.next() == nil && queue.next() == 3)
        #expect(queue.count == .init(shown: 3))
    }

    @Test("Never more than the limit wait: the oldest go")
    func limit() {
        var queue = Queue()
        (1...8).forEach { queue.add($0) }
        #expect(queue.count.dropped == 8 - Queue.limit)
        #expect(queue.takeAll() == [4, 5, 6, 7, 8] && queue.isResting)
    }

    @Test("A delay that a pause of the connection left behind gets shorter again, one picture a second")
    func shorter() {
        var queue = Queue()
        (1...5).forEach { queue.add($0) }
        _ = queue.next()
        for number in 0..<(3 * Queue.window) {
            queue.add(6 + number)
            _ = queue.next()
        }
        // Five waited, and at least one stays as the reserve.
        #expect(queue.count.dropped >= 2 && queue.count.repeated == 0)
        for number in 0..<(5 * Queue.window) {
            queue.add(1000 + number)
            _ = queue.next()
        }
        var left = 0
        while queue.next() != nil { left += 1 }
        #expect((1...2).contains(left))
    }
}

/// How pictures and refreshes come together. No screen is needed: the tests give the beats.
struct PictureBeatTests {
    private final class Shown: Sendable {
        let pictures = Mutex<[Int]>([])
        let time = Mutex(100.0)
    }

    private let shown = Shown()
    private let length = 1.0 / 60
    private var pictures: [Int] { shown.pictures.withLock { $0 } }

    private func make() -> PictureBeat<Int> {
        PictureBeat(now: { [shown] in shown.time.withLock { $0 } }, show: { [shown] new in shown.pictures.withLock { $0.append(new) } })
    }

    private func pass(_ seconds: Double) { shown.time.withLock { $0 += seconds } }

    private func beat(_ beat: PictureBeat<Int>) -> Bool {
        pass(length)
        return beat.beat(shown.time.withLock { $0 }, length: length)
    }

    @Test("Without a screen that gives beats, pictures go on at once")
    func noBeats() {
        let beats = make()
        (1...3).forEach { beats.came($0) }
        #expect(pictures == [1, 2, 3])
    }

    @Test("With beats, each picture waits for its own, and the beats end after the last one")
    func beats() {
        let beats = make()
        #expect(!beat(beats))
        [1, 2].forEach { beats.came($0) }
        #expect(pictures.isEmpty)
        #expect(beat(beats) && pictures.isEmpty)
        #expect(beat(beats) && pictures == [1])
        #expect(beat(beats) && pictures == [1, 2])
        var more = 1
        while beat(beats) { more += 1 }
        #expect(more == PictureQueue<Int>.rest)
    }

    @Test("The screen stops in the middle, as when another window covers this one: what waits goes on in its order")
    func stopped() {
        let beats = make()
        _ = beat(beats)
        [1, 2].forEach { beats.came($0) }
        beats.look()
        #expect(pictures.isEmpty)
        pass(0.2)
        beats.look()
        #expect(pictures == [1, 2])
        beats.came(3)
        #expect(pictures == [1, 2, 3])
        // The screen is back.
        #expect(!beat(beats))
        beats.came(4)
        #expect(pictures == [1, 2, 3])
        _ = (beat(beats), beat(beats))
        #expect(pictures == [1, 2, 3, 4])
    }

    @Test("Nothing goes on after the window closed")
    func closed() {
        let beats = make()
        _ = beat(beats)
        beats.came(1)
        beats.close()
        beats.came(2)
        _ = (beat(beats), beat(beats))
        #expect(pictures.isEmpty)
    }
}
