import AVFoundation
import Foundation

/// The part of the Mac that makes sound, so tests can run without one.
protocol AudioOutput: AnyObject {
    func start() throws
    func stop()
}

/// Decides from the packets alone when the output runs.
struct SilenceGate {
    /// One second at 48 kHz.
    static let stopAfterFrames = 48_000

    enum Action: Equatable { case skip, start, play, stop }

    private(set) var running = false
    private var silentFrames = 0

    mutating func next(frames: Int, silent: Bool) -> Action {
        guard silent else {
            silentFrames = 0
            defer { running = true }
            return running ? .play : .start
        }
        guard running else { return .skip }
        silentFrames += frames
        guard silentFrames >= Self.stopAfterFrames else { return .play }
        running = false
        return .stop
    }
}

/// Plays PCM packets and stops the output while the phone is silent. An engine that plays zeros
/// costs CPU and keeps the Mac awake.
final class AudioPlayback: @unchecked Sendable {
    let ring = PCMRingBuffer()
    var onLog: (@Sendable (String) -> Void)?
    /// Held while `gate` and the ring change together.
    private let lock = NSLock()
    private var gate = SilenceGate()
    // Starting takes 40 ms or more. On its own queue it does not hold up the packets.
    private let queue = DispatchQueue(label: "dev.mirror.audio", qos: .userInteractive)
    // Only the queue touches these two.
    private let output: any AudioOutput
    private var closed = false

    init(output: (PCMRingBuffer) -> any AudioOutput) {
        self.output = output(ring)
        ring.onDry = { [weak self] in self?.ranDry() }
    }

    /// Call from one thread.
    func play(_ pcm: Data) {
        let silent = Self.isSilent(pcm)
        lock.withLock { play(pcm, silent: silent) }
    }

    private func play(_ pcm: Data, silent: Bool) {
        switch gate.next(frames: pcm.count / 4, silent: silent) {
        case .skip:
            break
        case .play:
            ring.write(pcm, silent: silent)
        case .stop:
            queue.async { [self] in output.stop() }
        case .start:
            // Held first, so an output that has not stopped yet cannot take the first samples.
            ring.hold()
            ring.write(pcm)
            queue.async { [self] in
                guard !closed else { return }
                ring.release()
                do { try output.start() } catch { onLog?("Mac audio output failed: \(error)") }
            }
        }
    }

    /// Stops the output until the next sound, for a stream that broke off without its silence.
    /// Call it as you call `play`: one at a time.
    func rest() { lock.withLock { stopUntilNextSound() } }

    /// The packets stopped without a full second of silence. The phone holds back longer silence,
    /// and drops old packets on a slow network, so the end of a sound can go missing. A last packet or two
    /// may wait here: too little to start with, so they would never play.
    private func ranDry() {
        // Not on the audio thread: stopping the output waits for that thread.
        queue.async { [self] in
            lock.withLock { if ring.isDry { stopUntilNextSound() } }
        }
    }

    private func stopUntilNextSound() {
        guard gate.running else { return }
        gate = SilenceGate()
        queue.async { [self] in output.stop() }
    }

    /// For good: later packets do not start the output again.
    func stop() {
        queue.async { [self] in
            closed = true
            output.stop()
        }
    }

    /// Waits until the output has done what the packets so far asked for.
    func settle() { queue.sync {} }

    /// Noise in the last bit counts as silence: a sample of 1 is 90 dB below full volume.
    static func isSilent(_ pcm: Data) -> Bool {
        pcm.prefix(pcm.count & ~1).withUnsafeBytes { raw in
            raw.bindMemory(to: Int16.self).allSatisfy { (-1...1).contains(Int16(littleEndian: $0)) }
        }
    }
}

/// The Mac's default output. Each start picks up the device that is the default then.
final class EngineOutput: AudioOutput {
    private let ring: PCMRingBuffer
    private var engine: AVAudioEngine?

    init(ring: PCMRingBuffer) { self.ring = ring }

    func start() throws {
        let engine = engine ?? makeEngine()
        self.engine = engine
        try engine?.start()
    }

    func stop() { engine?.stop() }

    private func makeEngine() -> AVAudioEngine? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2) else { return nil }
        let engine = AVAudioEngine()
        let ring = self.ring
        let source = AVAudioSourceNode(format: format) { _, _, frameCount, bufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            ring.read(count: Int(frameCount), left: left, right: right)
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        return engine
    }
}
