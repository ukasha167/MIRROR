import Foundation
import Testing
@testable import MirrorLink

/// The bit rate on networks of a known speed. The phone's queue follows the rules of `VideoQueue.java`: a frame that
/// waits over 250 ms empties it, and the picture goes on with a key frame. Not a real network: that needs the phone.
@Suite("Bit rate on a slow network")
struct SlowNetworkTests {
    private struct Second {
        let target: UInt32
        let drops: UInt32
        let isStarved: Bool
    }

    /// The encoder fills the rate it is told, 60 frames a second, as while an app scrolls.
    private struct Network {
        private static let step = 1.0 / 60
        private static let oldest = 0.25
        private var waiting: [(bits: Double, age: Double)] = []
        private var dropped: UInt32 = 0
        private var needsKey = false
        var control: BitRateControl

        init(_ start: UInt32) { control = BitRateControl(target: start) }

        /// `speed` is what the network carries in bits per second.
        mutating func run(_ seconds: Int, speed: Double) -> [Second] {
            (0..<seconds).map { _ in second(speed) }
        }

        private mutating func second(_ speed: Double) -> Second {
            let before = dropped
            for _ in 0..<60 { frame(speed) }
            let bits = waiting.reduce(0) { $0 + $1.bits }
            let report = LinkReport(
                queuedBytes: UInt32(bits / 8), oldestQueuedMs: UInt16((waiting.first?.age ?? 0) * 1000), droppedFrames: dropped, bitRate: control.target)
            // A ping waits behind nothing on the phone, but behind the bytes that are in the network already.
            control = control.next(report, roundTrip: .milliseconds(5))
            return Second(target: control.target, drops: dropped - before, isStarved: control.isStarved)
        }

        private mutating func frame(_ speed: Double) {
            // A key frame is about six times as large as another one.
            waiting.append((Double(control.target) * Self.step * (needsKey ? 6 : 1), 0))
            needsKey = false
            var room = speed * Self.step
            while room > 0, let first = waiting.first {
                if first.bits > room { waiting[0].bits -= room; room = 0 } else { room -= first.bits; waiting.removeFirst() }
            }
            for index in waiting.indices { waiting[index].age += Self.step }
            // The first one is being written, and only the others can go.
            guard waiting.count > 1, waiting[1].age > Self.oldest else { return }
            dropped += UInt32(waiting.count - 1)
            waiting.removeLast(waiting.count - 1)
            needsKey = true
        }
    }

    @Test("A network that gets slow: the picture runs again within 5 s, and then breaks at most once in 10 s", arguments: [16.0, 10, 6, 4, 3])
    func slower(megabits: Double) {
        var network = Network(24_000_000)
        _ = network.run(10, speed: 200e6)
        let seconds = network.run(120, speed: megabits * 1e6)
        #expect(seconds[5...].count { $0.drops > 0 } <= 12, "\(seconds.map(\.drops))")
        // It uses what is there, and not only the least.
        let average = seconds[20...].map { Double($0.target) }.reduce(0, +) / 100
        #expect(average > megabits * 1e6 * 0.55 && average < megabits * 1e6 * 1.1, "\(average / 1e6) of \(megabits) Mbit/s")
        #expect(!seconds[10...].contains { $0.isStarved })
    }

    @Test("Below 2 Mbit/s it says that the network is too slow, and stops saying so when that is over")
    func tooSlow() {
        var network = Network(8_000_000)
        let bad = network.run(30, speed: 1e6)
        #expect(bad.last?.target == BitRateControl.lowest)
        #expect(bad[10...].count { $0.isStarved } >= 15, "\(bad.map(\.isStarved))")
        let good = network.run(120, speed: 100e6)
        #expect(!good[5...].contains { $0.isStarved || $0.drops > 0 })
        #expect(good.last?.target == BitRateControl.highest)
    }

    @Test("One bad second costs no more than a minute of quality")
    func hiccup() {
        var network = Network(24_000_000)
        _ = network.run(5, speed: 100e6)
        _ = network.run(1, speed: 0.5e6)
        let after = network.run(60, speed: 100e6)
        #expect(!after[3...].contains { $0.drops > 0 })
        #expect(after.last.map { $0.target >= 20_000_000 } == true, "\(after.map { $0.target / 1_000_000 })")
    }
}
