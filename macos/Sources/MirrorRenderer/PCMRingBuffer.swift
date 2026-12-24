import Foundation

/// Interleaved stereo s16 samples between the socket and the audio thread.
///
/// Wi-Fi delivers packets in bursts, so playback waits until `startFrames` are queued, and
/// drops the oldest samples once more than `maxFrames` wait (lag would otherwise grow for good
/// after each stall).
public final class PCMRingBuffer: @unchecked Sendable {
    public let startFrames: Int
    public let maxFrames: Int
    /// Most frames kept while the output starts: half a second. The Mac's speakers take 40 ms.
    static let heldFrames = 24_000
    /// Two seconds: longer than most gaps on Wi-Fi.
    static let dryLimit = 96_000

    /// Runs once on the audio thread when `dryLimit` frames in a row found nothing to play. Set it
    /// before the output starts.
    var onDry: (@Sendable () -> Void)?

    private let lock = NSLock()
    private var samples: [Int16] = []
    private var head = 0
    private var playing = false
    private var held = false
    private var dryFrames = 0
    /// Frames that may wait now. Above `maxFrames` only after a slow start, see `release`.
    private var limit: Int

    /// Defaults: start after 60 ms, keep at most 120 ms (48 kHz). The phone sends a burst at
    /// the start of a session; with a 200 ms cap, sound then stayed about 140 ms late.
    public init(startFrames: Int = 2_880, maxFrames: Int = 5_760) {
        self.startFrames = startFrames
        self.maxFrames = maxFrames
        limit = maxFrames
    }

    public var queuedFrames: Int { lock.withLock { queued } }
    /// Nothing plays, and what is queued is too little to start.
    var isDry: Bool { lock.withLock { !playing && !held && queued < startFrames } }
    private var queued: Int { (samples.count - head) / 2 }

    /// Empties the buffer for a new sound and plays nothing until `release`.
    func hold() {
        lock.withLock {
            samples.removeAll(keepingCapacity: true)
            head = 0
            playing = false
            held = true
            dryFrames = 0
            limit = max(maxFrames, Self.heldFrames)
        }
    }

    /// The output is about to read. What queued up meanwhile plays from its first sample, even
    /// when that is more than `maxFrames`. The lag this leaves goes away in the next silence.
    func release() { lock.withLock { held = false } }

    /// `silent` samples are left out while more than `maxFrames` wait.
    public func write(_ pcm: Data, silent: Bool = false) {
        lock.withLock {
            if silent, playing {
                guard queued <= maxFrames else { return }
                limit = maxFrames
            }
            // Whole frames only, or left and right would swap from here on.
            pcm.prefix(pcm.count & ~3).withUnsafeBytes { raw in
                samples.append(contentsOf: raw.bindMemory(to: Int16.self).lazy.map { Int16(littleEndian: $0) })
            }
            let excess = queued - limit
            if excess > 0 { head += excess * 2 }
            if head > 48_000 {
                samples.removeFirst(head)
                head = 0
            }
        }
    }

    /// Fills `left` and `right` with `count` frames as floats; silence where none are queued.
    public func read(count: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        let ranDry = lock.withLock {
            if !playing, !held, queued >= startFrames {
                playing = true
                limit = min(limit, max(maxFrames, queued + maxFrames - startFrames))
            }
            let n = playing ? min(count, queued) : 0
            for i in 0..<n {
                left[i] = Float(samples[head + 2 * i]) / 32_768
                right[i] = Float(samples[head + 2 * i + 1]) / 32_768
            }
            head += 2 * n
            for i in n..<count {
                left[i] = 0
                right[i] = 0
            }
            // Ran dry: wait for a fresh cushion instead of clicking on every late packet.
            if n < count { playing = false }
            let before = dryFrames
            dryFrames = n > 0 ? 0 : before + count
            return before < Self.dryLimit && dryFrames >= Self.dryLimit
        }
        if ranDry { onDry?() }
    }
}
