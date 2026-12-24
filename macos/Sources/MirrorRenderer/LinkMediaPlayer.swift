import CoreMedia
import CoreVideo
import Foundation
import MirrorLink

/// Decodes the picture and plays the sound of one session on the link.
///
/// It decodes on the thread where the picture arrived. A Mac that falls behind then slows the phone down, and
/// no queue grows here.
public final class LinkMediaPlayer: LinkMediaSink, @unchecked Sendable {
    public enum Event: Equatable, Sendable {
        case size(width: Int, height: Int)
        /// Nothing new can be shown before the next key frame. Comes at most once a second.
        case needsKeyFrame
        /// The picture goes on without sound.
        case noSound(String)
    }

    private let onPicture: @Sendable (CVPixelBuffer, CMTime) -> Void
    private let onEvent: @Sendable (Event) -> Void
    private let keyFrames: KeyFrameRequester
    private let playback: AudioPlayback

    // Only the session touches these two, and it makes one call at a time.
    private var decoder: (codec: VideoCodec, decoder: VideoDecoder)?
    private var size = (width: 0, height: 0)

    private let lock = NSLock()
    private var closed = false
    private var playsSound = false

    /// `onPicture` runs on a VideoToolbox thread, in the order of the pictures.
    public convenience init(
        onPicture: @escaping @Sendable (CVPixelBuffer, CMTime) -> Void, onEvent: @escaping @Sendable (Event) -> Void
    ) {
        self.init(playback: AudioPlayback(output: { EngineOutput(ring: $0) }), onPicture: onPicture, onEvent: onEvent)
    }

    init(
        playback: AudioPlayback, keyFrameInterval: DispatchTimeInterval = .seconds(1),
        onPicture: @escaping @Sendable (CVPixelBuffer, CMTime) -> Void, onEvent: @escaping @Sendable (Event) -> Void
    ) {
        self.playback = playback
        self.onPicture = onPicture
        self.onEvent = onEvent
        keyFrames = KeyFrameRequester(interval: keyFrameInterval, queue: DispatchQueue(label: "dev.mirror.link.keyframes")) {
            onEvent(.needsKeyFrame)
        }
        playback.onLog = { onEvent(.noSound($0)) }
    }

    /// For good. Pictures still in the decoder are not shown any more.
    public func close() {
        lock.withLock { closed = true }
        playback.stop()
    }

    /// The sound broke off. The Mac's output stops until sound arrives again.
    public func restSound() { lock.withLock { playback.rest() } }

    private var isClosed: Bool { lock.withLock { closed } }

    // MARK: - LinkMediaSink

    public func videoConfig(_ config: VideoConfig) {
        guard !isClosed else { return }
        let (width, height) = (Int(config.width), Int(config.height))
        let sides = 1...VideoWire.maxSide
        // The decoder checks the size in the parameter sets itself, and refuses a bad one.
        if sides.contains(width), sides.contains(height), (width, height) != size {
            size = (width, height)
            onEvent(.size(width: width, height: height))
        }
        decoder(for: config.codec == .h265 ? .h265 : .h264)
            .decode(VideoPacket(pts: 0, isConfig: true, isKey: false, payload: config.parameterSets))
    }

    public func videoFrame(_ frame: VideoFrame) {
        guard !isClosed, let decoder = decoder?.decoder else { return }
        if frame.keyFrame { keyFrames.keyFrameArrived() }
        // A time that CMTime cannot hold would end the app.
        let pts = min(frame.timeUs, UInt64(Int64.max))
        decoder.decode(VideoPacket(pts: pts, isConfig: false, isKey: frame.keyFrame, payload: frame.data))
    }

    public func audioConfig(_ config: AudioConfig) {
        let isPCM = config.codec == .pcm && config.sampleRate == 48_000 && config.channels == 2
        lock.withLock {
            // The stream starts again, perhaps in the middle of what was a sound.
            playback.rest()
            playsSound = isPCM
        }
        if config.codec == .none { return onEvent(.noSound("the phone could not capture its sound")) }
        guard !isPCM else { return }
        onEvent(.noSound("sound arrived as \(config.codec), \(config.sampleRate) Hz, \(config.channels) channels. "
            + "Expected pcm, 48000 Hz, 2 channels"))
    }

    public func audioPacket(_ packet: AudioPacket) {
        lock.withLock { if playsSound, !closed { playback.play(packet.data) } }
    }

    // MARK: - Decoder

    private func decoder(for codec: VideoCodec) -> VideoDecoder {
        if let decoder, decoder.codec == codec { return decoder.decoder }
        // First the pictures of the old codec, then those of the new one.
        decoder?.decoder.finish()
        let new = VideoDecoder(
            codec: codec,
            onPicture: { [weak self] picture, pts in
                guard let self, !isClosed else { return }
                onPicture(picture, pts)
            },
            onLost: { [weak self] _ in
                guard let self, !isClosed else { return }
                keyFrames.request()
            })
        decoder = (codec, new)
        return new
    }
}

extension VideoPacket {
    fileprivate init(pts: UInt64, isConfig: Bool, isKey: Bool, payload: Data) {
        self.init(pts: pts, isConfig: isConfig, isKey: isKey, payload: PacketBuffer(sharing: payload))
    }
}
