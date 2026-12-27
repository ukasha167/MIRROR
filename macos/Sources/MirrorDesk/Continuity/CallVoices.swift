import AVFoundation
import MirrorRenderer

/// The Mac's microphone and speakers during a call, so tests run without them.
@MainActor
protocol CallVoices: AnyObject {
    /// Asks the user the first time.
    func mayListen() async -> Bool
    /// `heard` gets 16-bit mono sound at 16 kHz from the microphone, on any thread.
    func start(heard: @escaping @Sendable (Data) -> Void) throws
    func play(_ pcm: Data)
    var isMuted: Bool { get set }
    func stop()
}

/// macOS takes the caller's voice out of the microphone, so a call works without headphones.
@MainActor
final class MacVoices: CallVoices {
    private static let rate = 16_000.0
    private var engine: AVAudioEngine?
    private var ring: PCMRingBuffer?
    private var change: (any NSObjectProtocol)?
    private var heard: (@Sendable (Data) -> Void)?
    private let mute = Mute()
    var isMuted: Bool { get { mute.isOn } set { mute.isOn = newValue } }

    func mayListen() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

    func start(heard: @escaping @Sendable (Data) -> Void) throws {
        stop()
        self.heard = heard
        try beginAnyhow(heard)
        // Headphones came or went. The engine has stopped, and the new device may have another format.
        change = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
            let changed = (note.object as? AVAudioEngine).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self, let engine = self.engine, changed == ObjectIdentifier(engine), !engine.isRunning, let heard = self.heard else { return }
                self.halt()
                try? self.beginAnyhow(heard)
            }
        }
    }

    /// Some devices, such as a recording interface, refuse voice processing. A call with an echo is better than none.
    private func beginAnyhow(_ heard: @escaping @Sendable (Data) -> Void) throws {
        do { try begin(heard, cleans: true) } catch { try begin(heard, cleans: false) }
    }

    private func begin(_ heard: @escaping @Sendable (Data) -> Void, cleans: Bool) throws {
        let engine = AVAudioEngine()
        // Starts after 60 ms and keeps at most 160 ms, or the two sides talk over each other.
        let ring = PCMRingBuffer(startFrames: 960, maxFrames: 2_560)
        let input = engine.inputNode
        if cleans { try input.setVoiceProcessingEnabled(true) }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 2),
              let microphone = VoiceConverter(from: input.outputFormat(forBus: 0), rate: Self.rate) else {
            throw CocoaError(.featureUnsupported)
        }
        let source = Self.source(ring, format)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        Self.listen(input, microphone, mute, heard)
        engine.prepare()
        try engine.start()
        (self.engine, self.ring) = (engine, ring)
    }

    // Both blocks run on audio threads, so they are made outside the main actor.
    nonisolated private static func source(_ ring: PCMRingBuffer, _ format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, count, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard buffers.count >= 2, let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            ring.read(count: Int(count), left: left, right: right)
            return noErr
        }
    }

    nonisolated private static func listen(_ input: AVAudioInputNode, _ converter: VoiceConverter, _ mute: Mute, _ heard: @escaping @Sendable (Data) -> Void) {
        input.installTap(onBus: 0, bufferSize: 960, format: nil) { buffer, _ in 
            let pieces = converter.pieces(of: buffer)
            if !mute.isOn { pieces.forEach(heard) }
        }
    }

    func play(_ pcm: Data) { ring?.write(Self.stereo(pcm)) }

    /// The ring holds two channels.
    nonisolated static func stereo(_ mono: Data) -> Data {
        var both = Data(capacity: mono.count * 2)
        let bytes = [UInt8](mono.prefix(mono.count & ~1))
        for at in stride(from: 0, to: bytes.count, by: 2) { both.append(contentsOf: [bytes[at], bytes[at + 1], bytes[at], bytes[at + 1]]) }
        return both
    }

    func stop() {
        if let change { NotificationCenter.default.removeObserver(change) }
        (change, heard, isMuted) = (nil, nil, false)
        halt()
    }

    private func halt() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        (engine, ring) = (nil, nil)
    }
}

/// The audio thread reads it.
private final class Mute: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isOn: Bool { get { lock.withLock { value } } set { lock.withLock { value = newValue } } }
}

/// From the microphone's format to pieces of 20 ms for the link. One thread uses it.
final class VoiceConverter: @unchecked Sendable {
    /// 20 ms of 16-bit samples at 16 kHz.
    static let pieceBytes = 640
    private let converter: AVAudioConverter
    private let target: AVAudioFormat
    private var rest = Data()

    init?(from source: AVAudioFormat, rate: Double) {
        guard source.sampleRate > 0, source.channelCount > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: source, to: target) else { return nil }
        // With voice processing the Mac's microphones come as up to 9 channels, and the first is the clean voice.
        converter.channelMap = [0]
        (self.converter, self.target) = (converter, target)
    }

    func pieces(of buffer: AVAudioPCMBuffer) -> [Data] {
        let room = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: room) else { return [] }
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
        converter.convert(to: out, error: nil) { _, status in
            defer { next = nil }
            status.pointee = next == nil ? .noDataNow : .haveData
            return next
        }
        if let samples = out.int16ChannelData { rest.append(Data(bytes: samples[0], count: Int(out.frameLength) * 2)) }
        var pieces: [Data] = []
        while rest.count >= Self.pieceBytes {
            pieces.append(Data(rest.prefix(Self.pieceBytes)))
            rest = Data(rest.dropFirst(Self.pieceBytes))
        }
        return pieces
    }
}
