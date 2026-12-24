import Foundation
import Testing
@testable import MirrorRenderer

/// Stopping the output in silence and starting it again, with a fake output.
struct AudioPlaybackTests {
    /// Reads from the ring only between `start` and `stop`, as the audio thread does.
    final class FakeOutput: AudioOutput {
        let ring: PCMRingBuffer
        private(set) var calls: [String] = []
        init(ring: PCMRingBuffer) { self.ring = ring }
        func start() { calls.append("start") }
        func stop() { calls.append("stop") }

        /// The left samples the next `count` frames play.
        func play(_ count: Int) -> [Int] {
            var left = [Float](repeating: 0, count: count), right = left
            ring.read(count: count, left: &left, right: &right)
            return left.map { Int($0 * 32_768) }
        }
    }

    /// 20 ms, the size the phone sends. Samples count up from `first`; 0 gives silence.
    private func packet(from first: Int = 0) -> Data {
        (0..<960).reduce(into: Data(capacity: 3840)) { data, i in
            let sample = Int16(first == 0 ? 0 : first + i).littleEndian
            withUnsafeBytes(of: sample) { data += $0; data += $0 }
        }
    }

    private func setUp() throws -> (AudioPlayback, FakeOutput) {
        var made: FakeOutput?
        let playback = AudioPlayback { ring in
            let output = FakeOutput(ring: ring)
            made = output
            return output
        }
        return (playback, try #require(made))
    }

    @Test("Silence alone never starts the output")
    func silentSession() throws {
        let (playback, output) = try setUp()
        for _ in 0..<200 { playback.play(packet()) }
        playback.settle()
        #expect(output.calls == [])
        #expect(playback.ring.queuedFrames == 0)
    }

    @Test("The output stops after 1 s of silence, not before")
    func stops() throws {
        let (playback, output) = try setUp()
        playback.play(packet(from: 100))
        for _ in 0..<49 { playback.play(packet()) }
        playback.settle()
        #expect(output.calls == ["start"])
        playback.play(packet())
        playback.settle()
        #expect(output.calls == ["start", "stop"])
    }

    @Test("A sound within the second starts the count again")
    func shortPause() throws {
        let (playback, output) = try setUp()
        for _ in 0..<3 {
            playback.play(packet(from: 100))
            for _ in 0..<49 { playback.play(packet()) }
        }
        playback.settle()
        #expect(output.calls == ["start"])
    }

    @Test("The output stops after 2 s without packets, and the next sound plays from its first sample")
    func packetsStop() throws {
        let (playback, output) = try setUp()
        // The rest of the second of silence never arrives.
        for i in 0..<4 { playback.play(packet(from: 100 + i * 960)) }
        playback.settle()
        _ = output.play(3840)
        _ = output.play(PCMRingBuffer.dryLimit - 1)
        playback.settle()
        #expect(output.calls == ["start"])
        _ = output.play(1)
        // The first wait is for the decision, the second for the stop.
        playback.settle()
        playback.settle()
        #expect(output.calls == ["start", "stop"])

        for i in 0..<4 { playback.play(packet(from: 1000 + i * 960)) }
        playback.settle()
        #expect(output.calls == ["start", "stop", "start"])
        #expect(output.play(3840) == Array(1000..<4840))
    }

    @Test("One late packet is too little to play, and does not keep the output running")
    func shortTail() throws {
        let (playback, output) = try setUp()
        for i in 0..<4 { playback.play(packet(from: 100 + i * 960)) }
        playback.settle()
        _ = output.play(3840 + 480)
        playback.play(packet(from: 100))
        _ = output.play(PCMRingBuffer.dryLimit)
        playback.settle()
        playback.settle()
        #expect(output.calls == ["start", "stop"])
        // What is left of it does not play before the next sound.
        for i in 0..<4 { playback.play(packet(from: 1000 + i * 960)) }
        playback.settle()
        #expect(output.play(3840) == Array(1000..<4840))
        // A sound that waits for its output is no leftover.
        playback.ring.hold()
        #expect(!playback.ring.isDry)
    }

    @Test("A late packet keeps the output running")
    func latePacket() throws {
        let (playback, output) = try setUp()
        for i in 0..<4 { playback.play(packet(from: 100 + i * 960)) }
        playback.settle()
        for _ in 0..<3 {
            _ = output.play(3840 + PCMRingBuffer.dryLimit - 960)
            for i in 0..<4 { playback.play(packet(from: 100 + i * 960)) }
        }
        playback.settle()
        #expect(output.calls == ["start"])
    }

    @Test("The sound after a silence plays from its first sample, even when the output is slow to start")
    func resume() throws {
        let (playback, output) = try setUp()
        playback.play(packet(from: 100))
        for _ in 0..<50 { playback.play(packet()) }
        // 200 ms arrive before the output reads: more than the 120 ms the buffer normally keeps.
        for i in 0..<10 { playback.play(packet(from: 1000 + i * 960)) }
        playback.settle()
        #expect(output.calls == ["start", "stop", "start"])
        #expect(output.play(4800) == Array(1000..<5800))
        // It goes on without a gap while more arrives.
        for i in 10..<13 { playback.play(packet(from: 1000 + i * 960)) }
        #expect(output.play(4800) == Array(5800..<10_600))
    }

    @Test("The lag of a slow start goes away in the next silence")
    func catchesUp() throws {
        let (playback, output) = try setUp()
        for _ in 0..<10 { playback.play(packet(from: 1000)) }
        playback.settle()
        _ = output.play(480)
        for _ in 0..<20 {
            playback.play(packet())
            _ = output.play(960)
        }
        #expect(playback.ring.queuedFrames <= playback.ring.maxFrames)
    }

    @Test("An output that has not stopped yet takes nothing from the next sound")
    func held() {
        let ring = PCMRingBuffer()
        let output = FakeOutput(ring: ring)
        ring.hold()
        for i in 0..<4 { ring.write(packet(from: 1000 + i * 960)) }
        #expect(output.play(480) == Array(repeating: 0, count: 480))
        ring.release()
        #expect(output.play(480) == Array(1000..<1480))
    }

    @Test("What waits for an output that never starts stays below half a second")
    func bounded() {
        let ring = PCMRingBuffer()
        ring.hold()
        for _ in 0..<100 { ring.write(packet(from: 1)) }
        #expect(ring.queuedFrames == PCMRingBuffer.heldFrames)
    }

    @Test("After stop, a late packet does not start the output")
    func stopped() throws {
        let (playback, output) = try setUp()
        playback.stop()
        playback.play(packet(from: 100))
        playback.settle()
        #expect(output.calls == ["stop"])
    }

    @Test("Noise in the last bit is silence; an odd byte count is not a crash")
    func silence() {
        #expect(AudioPlayback.isSilent(Data([1, 0, 0xFF, 0xFF, 0, 0, 0, 0])))
        #expect(!AudioPlayback.isSilent(Data([0, 0, 2, 0])))
        #expect(AudioPlayback.isSilent(Data([0, 0, 9])))
        let ring = PCMRingBuffer()
        ring.write(Data([1, 0, 1, 0, 1, 0, 9]))
        #expect(ring.queuedFrames == 1)
    }
}
