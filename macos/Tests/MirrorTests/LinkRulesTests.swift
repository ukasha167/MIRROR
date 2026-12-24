import Foundation
import Testing
@testable import MirrorLink

@Suite("Link heartbeat")
struct LinkHeartbeatTests {
    private let start = Duration.seconds(50)

    /// Runs the heartbeat to `end` the way the session does and returns the pings and each change.
    private func run(_ beat: inout Heartbeat, from start: Duration, to end: Duration) -> (pings: [Duration], changes: [String]) {
        var pings: [Duration] = [], changes: [String] = []
        var health = beat.health
        while beat.nextStep <= end {
            let now = beat.nextStep
            if beat.step(now: now) != nil { pings.append(now - self.start) }
            if beat.health != health { changes.append("\(beat.health) \(now - self.start)") }
            health = beat.health
        }
        return (pings, changes)
    }

    @Test("A picture counts from the moment it arrived, also when the session hears of it later")
    func media() {
        let start = Duration.seconds(100)
        var beat = Heartbeat(now: start)
        _ = beat.step(now: start) // a ping without an answer
        beat.heardMedia(at: start - .seconds(1))
        _ = beat.step(now: start + .milliseconds(700))
        #expect(beat.health == .late)
        beat.heardMedia(at: start + .milliseconds(600))
        #expect(beat.health == .good)
        _ = beat.step(now: start + .milliseconds(2500))
        #expect(beat.health == .good)
        _ = beat.step(now: start + .milliseconds(2600))
        #expect(beat.health == .lost)
    }

    @Test("A ping every 500 ms, late 700 ms after the first unanswered one, lost after 2 s of silence")
    func silence() {
        var beat = Heartbeat(now: start)
        let (pings, changes) = run(&beat, from: start, to: start + .seconds(3))
        #expect(pings == [0, 500, 1000, 1500, 2000, 2500, 3000].map { .milliseconds($0) })
        #expect(changes == ["late 0.7 seconds", "lost 2.0 seconds"])
    }

    @Test("A phone that answers stays good, and one answer ends the silence")
    func recovery() {
        var beat = Heartbeat(now: start)
        for tick in 0..<20 {
            let now = start + Heartbeat.interval * tick
            let ping = beat.step(now: now)
            #expect(ping?.sequence == UInt32(tick + 1))
            beat.heard(now: now + .milliseconds(400))
            #expect(beat.health == .good)
        }
        let quiet = start + .seconds(9.9)
        #expect(run(&beat, from: quiet, to: quiet + .seconds(2)).changes == ["late 10.7 seconds", "lost 11.9 seconds"])
        beat.heard(now: start + .seconds(15))
        #expect(beat.health == .good)
    }

    @Test("After the Mac slept, silence counts at once")
    func sleep() {
        var beat = Heartbeat(now: start)
        _ = beat.step(now: start)
        beat.heard(now: start)
        _ = beat.step(now: start + .seconds(3600))
        #expect(beat.health == .lost)
        #expect(beat.nextStep == start + .seconds(3600) + Heartbeat.interval)
    }

    @Test("Round trip from Pong, and none from a Pong that answers nothing")
    func roundTrip() throws {
        var beat = Heartbeat(now: start)
        let sent = beat.step(now: start)
        let ping = try #require(sent)
        let now = start + .milliseconds(12)
        #expect(beat.roundTrip(Pong(sequence: 1, macTimeUs: ping.macTimeUs, phoneTimeUs: 0), now: now) == .milliseconds(12))
        #expect(beat.roundTrip(Pong(sequence: 2, macTimeUs: ping.macTimeUs, phoneTimeUs: 0), now: now) == nil)
        #expect(beat.roundTrip(Pong(sequence: 1, macTimeUs: .max, phoneTimeUs: 0), now: now) == nil)
        #expect(beat.roundTrip(Pong(sequence: 1, macTimeUs: 0, phoneTimeUs: 0), now: start + .seconds(100)) == nil)
    }
}

@Suite("Link media gate")
struct LinkMediaGateTests {
    private let config = VideoConfig(codec: .h265, width: 1, height: 2, parameterSets: Data())
    private let sound = AudioConfig(codec: .opus, sampleRate: 48000, channels: 2, setup: Data())

    private func frame(_ number: UInt64, key: Bool = false) -> VideoFrame {
        VideoFrame(timeUs: number, keyFrame: key, data: Data())
    }

    private func pass(_ gate: inout MediaGate, _ message: LinkMessage, _ route: Int) -> [MediaGate.Output] {
        gate.pass(message, from: route)
    }

    @Test("A stream starts with a configuration and a key frame")
    func start() {
        var gate = MediaGate()
        #expect(pass(&gate, .videoFrame(frame(1, key: true)), 1) == [])
        #expect(pass(&gate, .videoConfig(config), 1) == [])
        #expect(pass(&gate, .videoFrame(frame(2)), 1) == [])
        #expect(pass(&gate, .videoFrame(frame(3, key: true)), 1) == [.tookOver(route: 1), .videoConfig(config), .videoFrame(frame(3, key: true))])
        #expect(pass(&gate, .videoFrame(frame(4)), 1) == [.videoFrame(frame(4))])
        #expect(pass(&gate, .videoConfig(config), 1) == [.videoConfig(config)])
        #expect(pass(&gate, .videoFrame(frame(5)), 1) == [])
        #expect(pass(&gate, .videoFrame(frame(6, key: true)), 1) == [.videoFrame(frame(6, key: true))])
    }

    @Test("The old route delivers until the new one has a key frame, sound included")
    func switching() {
        var gate = MediaGate()
        _ = gate.pass(.videoConfig(config), from: 1)
        _ = gate.pass(.videoFrame(frame(1, key: true)), from: 1)
        #expect(pass(&gate, .audioConfig(sound), 1) == [.audioConfig(sound)])

        #expect(pass(&gate, .audioConfig(sound), 2) == [])
        #expect(pass(&gate, .audioPacket(AudioPacket(timeUs: 1, data: Data())), 2) == [])
        #expect(pass(&gate, .videoConfig(config), 2) == [])
        #expect(pass(&gate, .videoFrame(frame(2)), 2) == [])
        #expect(pass(&gate, .videoFrame(frame(2)), 1) == [.videoFrame(frame(2))])
        #expect(pass(&gate, .videoFrame(frame(3, key: true)), 2)
            == [.tookOver(route: 2), .videoConfig(config), .videoFrame(frame(3, key: true)), .audioConfig(sound)])
        #expect(pass(&gate, .videoFrame(frame(4, key: true)), 1) == [])
        #expect(pass(&gate, .audioPacket(AudioPacket(timeUs: 2, data: Data())), 1) == [])
        #expect(pass(&gate, .audioPacket(AudioPacket(timeUs: 2, data: Data())), 2).count == 1)
    }

    @Test("A route that was given up does not lend its configuration to the next")
    func abandoned() {
        var gate = MediaGate()
        _ = gate.pass(.videoConfig(config), from: 1)
        #expect(pass(&gate, .videoFrame(frame(1, key: true)), 2) == [])
        #expect(pass(&gate, .videoFrame(frame(1, key: true)), 1) == [])
    }
}

@Suite("Link bit rate")
struct LinkBitRateTests {
    private func report(oldest: UInt16 = 0, bytes: UInt32 = 0, dropped: UInt32 = 0) -> LinkReport {
        LinkReport(queuedBytes: bytes, oldestQueuedMs: oldest, droppedFrames: dropped, bitRate: 0)
    }

    private func run(_ control: BitRateControl, _ count: Int, _ report: LinkReport, trip: Duration? = .milliseconds(5)) -> BitRateControl {
        (0..<count).reduce(control) { control, _ in control.next(report, roundTrip: trip) }
    }

    @Test("It falls in seconds and rises in a minute, inside 2 to 24 Mbit/s")
    func range() {
        let fast = BitRateControl(target: 24_000_000)
        #expect(fast.next(report(oldest: 300), roundTrip: nil).target == 12_000_000)
        let low = run(fast, 4, report(oldest: 300))
        #expect(low.target == 2_000_000)
        #expect(run(low, 2, report()).target == 2_000_000)
        #expect(run(low, 3, report()).target == 2_200_000)
        #expect(run(low, 30, report()).target < 6_000_000)
        #expect(run(low, 100, report()).target == 24_000_000)
    }

    @Test("What counts as slow", arguments: [
        (LinkReport(queuedBytes: 0, oldestQueuedMs: 120, droppedFrames: 0, bitRate: 0), 5, UInt32(6_000_000)),
        (LinkReport(queuedBytes: 0, oldestQueuedMs: 50, droppedFrames: 0, bitRate: 0), 5, 8_000_000),
        (LinkReport(queuedBytes: 0, oldestQueuedMs: 0, droppedFrames: 1, bitRate: 0), 5, 4_000_000),
        (LinkReport(queuedBytes: 150_000, oldestQueuedMs: 0, droppedFrames: 0, bitRate: 0), 5, 6_000_000),
        (LinkReport(queuedBytes: .max, oldestQueuedMs: .max, droppedFrames: .max, bitRate: .max), 5, 4_000_000),
        (LinkReport(queuedBytes: 0, oldestQueuedMs: 0, droppedFrames: 0, bitRate: 0), 200, 6_000_000),
    ])
    func slow(report: LinkReport, tripMs: Int, expected: UInt32) {
        let control = BitRateControl(target: 8_000_000).next(self.report(), roundTrip: .milliseconds(5))
        #expect(control.next(report, roundTrip: .milliseconds(tripMs)).target == expected)
    }

    @Test("Old drops count once, and a network that is always slow to answer is not punished")
    func baseline() {
        let once = BitRateControl(target: 8_000_000).next(report(dropped: 5), roundTrip: nil)
        #expect(once.next(report(dropped: 5), roundTrip: nil).target == once.target)
        #expect(run(BitRateControl(target: 8_000_000), 3, report(), trip: .milliseconds(300)).target == 8_800_000)
    }

    @Test("Starved: the lowest rate is still too much")
    func starved() {
        let low = BitRateControl(target: 0)
        #expect(low.target == 2_000_000 && !low.isStarved)
        #expect(low.next(report(oldest: 200), roundTrip: nil).isStarved)
        #expect(!low.next(report(oldest: 200), roundTrip: nil).next(report(), roundTrip: nil).isStarved)
    }
}
