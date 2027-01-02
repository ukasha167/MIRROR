import AppKit
@testable import MirrorDeskCLI
import MirrorLink
@testable import MirrorRenderer
import Testing

@Suite("scroll-check: how evenly a list moves")
struct ScrollStudyTests {
    private static let beat = 1.0 / 60

    /// A stream in which picture `i` moved by `moves[i]`, is drawn on each frame and shown `lag` later.
    private func study(_ moves: [Int?], frames: [Int]? = nil, beats: [Int]? = nil, lag: Double = 0.1) -> ScrollStudy {
        let frames = frames ?? Array(moves.indices), beats = beats ?? frames
        let pictures = moves.indices.map { ScrollStudy.Picture(drawn: Double(frames[$0]) * Self.beat, arrived: 10 + Double(frames[$0]) * Self.beat, moved: moves[$0]) }
        let shown = moves.indices.map { ScrollStudy.Shown(time: 10 + lag + Double(beats[$0]) * Self.beat, picture: $0) }
        return ScrollStudy(hand: ScrollGesture(steps: []), sent: ScrollGesture(steps: []), scale: 3, pictures: pictures, shown: shown)
    }

    @Test func anEvenMovementIsEven() {
        let even = study([0] + Array(repeating: 12, count: 60))
        #expect(even.drawn().share == 0 && even.onScreen().share == 0 && even.drawn().steps == 58)
    }

    @Test func aFlingThatSlowsDownIsEven() {
        let fling = study((0..<80).map { Int(60 * pow(0.95, Double($0))) })
        #expect(fling.drawn().share == 0)
    }

    @Test("60 pictures a second that go 0, 24, 0, 24 pixels are uneven")
    func lumps() {
        #expect(study((0..<60).map { $0 % 2 == 0 ? 24 : 6 }).onScreen().share == 100)
    }

    @Test func aStartAnEndAndARestAreNoFault() {
        let moves = [0] + Array(repeating: 10, count: 20) + Array(repeating: 0, count: 10) + Array(repeating: -10, count: 20) + [0, 0]
        #expect(study(moves).onScreen().share == 0)
    }

    @Test func aPictureThatThePhoneDrewLateCountsAtThePhone() {
        // Frame 30 is missing, and the next picture makes up for it.
        let moves = [0] + Array(repeating: 10, count: 29) + [20] + Array(repeating: 10, count: 29)
        let late = study(moves, frames: Array(0..<30) + Array(31..<61))
        #expect(late.drawn().uneven >= 2)
    }

    @Test func aPictureThatWaitedOnTheMacCountsOnTheScreenOnly() {
        let moves = [0] + Array(repeating: 10, count: 59)
        let waited = study(moves, beats: Array(0..<30) + Array(31..<61))
        #expect(waited.drawn().uneven == 0)
        #expect(waited.onScreen().uneven >= 1)
    }

    @Test func anUnknownStepIsLeftOut() {
        #expect(study([0] + Array(repeating: 10, count: 20) + [nil] + Array(repeating: 10, count: 20)).onScreen().share == 0)
    }

    @Test func findsTheLag() throws {
        let gesture = ScrollGesture.usual, path = gesture.path
        func place(_ time: Double) -> Double { path.last { $0.time <= time }.map { $0.place * 3 } ?? 0 }
        let times = stride(from: 0.0, to: gesture.length + 0.5, by: Self.beat).map { $0 }
        let places = times.map { Int(place($0 - 0.09).rounded()) }
        let pictures = times.indices.map { ScrollStudy.Picture(drawn: times[$0], arrived: times[$0], moved: $0 == 0 ? 0 : places[$0] - places[$0 - 1]) }
        let study = ScrollStudy(hand: gesture, sent: gesture, scale: 3, pictures: pictures, shown: times.indices.map { .init(time: times[$0], picture: $0) })
        // The screen keeps each picture for a frame, so the content is half a frame later than the picture on average.
        #expect(abs(try #require(study.lag()) - 0.098) < 0.008)
    }

    @Test func lumpsMakeTheSteadyGestureUneven() {
        func share(_ gesture: ScrollGesture) -> Double { ScrollStudy(hand: gesture, sent: gesture, scale: 3, pictures: [], shown: []).fingers(held: true).share }
        #expect(share(.steady.lumped(every: 2 * Self.beat)) > share(.steady) + 30)
    }

    // MARK: - The gesture

    @Test func aGestureFileComesBackAsItWas() throws {
        let gesture = try ScrollGesture(text: "# a comment\n" + ScrollGesture.usual.text)
        #expect(gesture.text == ScrollGesture.usual.text)
        #expect(gesture.drags.count == 10 && gesture.twice.drags.count == 20)
    }

    @Test("A broken line is refused", arguments: ["1\tchanged\t0", "x\tchanged\t0\t1", "1\tjumped\t0\t1", "1\tchanged\tnan\t1", "2\tbegan\t0\t0\n1\tchanged\t0\t1", ""])
    func broken(text: String) { #expect(throws: CheckFailure.self) { try ScrollGesture(text: text) } }

    @Test("An event carries the step as the trackpad would", arguments: [3.0, -41.0, 0.0])
    func event(points: Double) throws {
        let event = try ScrollPlayer.event(.init(time: 0, phase: .changed, dx: -2, dy: points), at: CGPoint(x: 10, y: 20), 1234.5)
        #expect(event.hasPreciseScrollingDeltas && event.phase == .changed && event.momentumPhase.isEmpty)
        #expect(event.scrollingDeltaY == points && event.scrollingDeltaX == -2)
        #expect(abs(event.timestamp - 1234.5) < 0.001)
    }

    // MARK: - The rows

    /// Lines of equal height with another brightness each, as in a list of apps, under a header that stays.
    private func rows(at top: Int, equal: Bool = false) -> PictureRows {
        func light(_ strip: Int, _ y: Int) -> Float {
            guard y % 60 < 24 else { return 230 }
            // The high bits of a product: near lines are not alike.
            let mixed = (UInt64(y / 60) &* 4 &+ UInt64(strip) &+ 1) &* 0x9E37_79B9_7F4A_7C15
            return equal ? 90 : Float((mixed ^ mixed >> 29) &* 0xBF58_476D_1CE4_E5B9 >> 57) + 40
        }
        let values = (0..<PictureRows.strips).flatMap { strip in (0..<1200).map { y in y < 100 ? Float(50) : light(strip, y - 100 + top) } }
        return PictureRows(values: values, height: 1200)
    }
    private let edges = PictureRows.Edges(header: 100, footer: 0)

    @Test("Finds how far the content moved, up and down", arguments: [0, 1, -1, 37, -180, 333])
    func moved(by: Int) { #expect(rows(at: 2000 - by).moved(since: rows(at: 2000), edges) == by) }

    @Test func amongEqualLinesTheExpectedPlaceWins() {
        #expect(rows(at: 2000 - 50, equal: true).moved(since: rows(at: 2000, equal: true), edges, expected: 45) == 50)
        #expect(rows(at: 2000 + 10, equal: true).moved(since: rows(at: 2000, equal: true), edges, expected: -12) == -10)
    }

    @Test func anotherPageIsNoMovement() {
        let other = PictureRows(values: (0..<4800).map { Float(($0 &* 7919) % 251) }, height: 1200)
        #expect(other.moved(since: rows(at: 0), edges) == nil)
    }
}
