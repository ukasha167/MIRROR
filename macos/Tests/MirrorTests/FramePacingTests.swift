@testable import MirrorDeskCLI
import Testing

struct FramePacingTests {
    private static let beat = 1.0 / 60

    /// Pictures drawn `rate` times a second. `delays`, in beats, says how long each one travels, over and over.
    private func stream(_ number: Int, rate: Double = 60, delays: [Double] = [0], from start: Double = 0) -> [FramePacing.Picture] {
        (0..<number).map { index in
            let drawn = start + Double(index) / rate
            return .init(arrived: 1000 + drawn + delays[index % delays.count] * Self.beat, drawn: drawn)
        }
    }

    @Test func anEvenStreamIsSmooth() {
        let count = FramePacing(pictures: stream(120), beat: Self.beat).count(phases: 4)
        #expect(count.beats > 400)
        #expect(count.bad == 0)
    }

    @Test func twiceTheRateIsSmoothToo() {
        #expect(FramePacing(pictures: stream(240, rate: 120), beat: Self.beat).count(phases: 4).bad == 0)
    }

    @Test func halfTheRateRepeatsEverySecondBeat() {
        let pacing = FramePacing(pictures: stream(60, rate: 30), beat: Self.beat)
        let count = pacing.count(phases: 1)
        #expect(abs(count.repeated - count.beats / 2) <= 1)
        #expect(pacing.lateOnPhone == 100)
    }

    @Test func aLateDeliveryRepeatsAndJumps_andHoldingRepairsIt() {
        // Every tenth picture arrives together with the next one.
        let pacing = FramePacing(pictures: stream(200, delays: [0, 0, 0, 0, 0, 0, 0, 0, 0, 1]), beat: Self.beat)
        let atOnce = pacing.count()
        #expect(atOnce.repeated > 0)
        #expect(atOnce.jumped > 0)
        #expect(pacing.count(hold: Self.beat * 1.01).bad == 0)
        #expect(pacing.lateOnPhone == 0)
    }

    @Test func aQueueShowsTwoThatArriveTogether() {
        let pacing = FramePacing(pictures: stream(200, delays: [0, 0, 0, 0, 0, 0, 0, 0, 0, 1]), beat: Self.beat)
        let (count, wait) = pacing.countQueue(limit: 3, phases: 4)
        #expect(count.bad == 0)
        #expect(wait > Self.beat && wait < 2 * Self.beat)
    }

    @Test func aQueueThatIsTooShortDropsPictures() {
        // Six pictures at once, every tenth of a second.
        let pictures = stream(60, delays: [5, 4, 3, 2, 1, 0])
        #expect(FramePacing(pictures: pictures, beat: Self.beat).countQueue(limit: 2).count.jumped > 0)
        #expect(FramePacing(pictures: pictures, beat: Self.beat).countQueue(limit: 7).count.jumped == 0)
    }

    @Test func aRestBetweenTwoMovesIsNotCounted() {
        let pictures = stream(60) + stream(60, from: 5)
        let pacing = FramePacing(pictures: pictures, beat: Self.beat)
        #expect(pacing.count(phases: 4).bad == 0)
        #expect(pacing.lateOnPhone == 0)
        #expect(abs(pacing.rate - 60) < 0.01)
    }

    @Test func nothingToCount() {
        for pictures in [[], stream(1)] {
            let pacing = FramePacing(pictures: pictures, beat: Self.beat)
            #expect(pacing.count() == .init())
            #expect(pacing.rate == 0)
            #expect(pacing.countQueue(limit: 3).count == .init())
            #expect(pacing.count().bad == 0)
        }
    }
}
