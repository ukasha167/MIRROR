import Foundation
import Network

/// Parses scrcpy's audio socket.
///
/// Layout (big-endian), with `send_stream_meta` and `send_frame_meta` on:
/// 1. `[0..4]` codec id. `0x00726177` ("raw") is 48 kHz stereo s16le PCM. `0` means the phone
///    could not capture audio and video goes on alone; `1` means a configuration error.
/// 2. Packets: `[0..8]` PTS in µs with flags (bit 63 session, bit 62 config, bit 61 key frame),
///    `[8..12]` payload size, then the payload.
public struct ScrcpyAudioDemuxer: Sendable {
    public enum Event: Equatable, Sendable {
        case codec(UInt32)
        /// The phone turned audio off for this session (code 0) or failed (code 1).
        case disabled(error: Bool)
        case pcm(Data)
    }

    public static let rawCodecID: UInt32 = 0x0072_6177
    /// Largest payload accepted. A raw packet is a few KiB; anything near this is a bad stream.
    public static let maxPayload = 1 << 20

    private var buffer = Data()
    private var codecRead = false

    public init() {}

    public mutating func feed(_ data: Data) throws -> [Event] {
        buffer.append(data)
        var events: [Event] = []
        if !codecRead {
            guard buffer.count >= 4 else { return events }
            let id = Self.u32(buffer, at: 0)
            buffer.removeFirst(4)
            codecRead = true
            if id <= 1 {
                buffer.removeAll()
                return [.disabled(error: id == 1)]
            }
            events.append(.codec(id))
        }
        while buffer.count >= 12 {
            let flags = buffer[buffer.startIndex]
            let size = Int(Self.u32(buffer, at: 8))
            guard size <= Self.maxPayload else {
                throw ScrcpyStreamError.networkFailure("Audio packet of \(size) bytes, limit \(Self.maxPayload)")
            }
            guard buffer.count >= 12 + size else { break }
            let payload = Data(buffer.dropFirst(12).prefix(size))
            buffer.removeFirst(12 + size)
            // Config packets (bit 62) carry codec setup; raw PCM has none worth playing.
            if flags & 0x40 == 0 { events.append(.pcm(payload)) }
        }
        return events
    }

    static func u32(_ data: Data, at offset: Int) -> UInt32 {
        let i = data.startIndex + offset
        return UInt32(data[i]) << 24 | UInt32(data[i + 1]) << 16 | UInt32(data[i + 2]) << 8 | UInt32(data[i + 3])
    }
}

/// Reads the audio socket and plays it on the Mac's default output.
final class ScrcpyAudioStream: @unchecked Sendable {
    private let connection: NWConnection
    private let playback = AudioPlayback(output: { EngineOutput(ring: $0) })
    private var demuxer = ScrcpyAudioDemuxer()
    private var stopped = false
    private let lock = NSLock()
    var onLog: (@Sendable (String) -> Void)? {
        didSet { playback.onLog = onLog }
    }

    init(connection: NWConnection) {
        self.connection = connection
    }

    func start(firstData: Data?) {
        if let firstData { handle(firstData) }
        readNext()
    }

    func stop() {
        lock.withLock { stopped = true }
        connection.cancel()
        playback.stop()
    }

    private var isStopped: Bool { lock.withLock { stopped } }

    private func readNext() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, error in
            guard let self, !self.isStopped else { return }
            if let data, !data.isEmpty { self.handle(data) }
            if done || error != nil { return }
            self.readNext()
        }
    }

    private func handle(_ data: Data) {
        do {
            for event in try demuxer.feed(data) {
                switch event {
                case .codec(ScrcpyAudioDemuxer.rawCodecID):
                    break
                case .codec(let id):
                    onLog?("Audio codec \(String(format: "0x%08x", id)) is not raw PCM; audio off")
                    stop()
                case .disabled(let error):
                    onLog?(error ? "Phone audio failed to start" : "Phone could not capture audio")
                case .pcm(let pcm):
                    playback.play(pcm)
                }
            }
        } catch {
            onLog?("Audio stream: \(error)")
            stop()
        }
    }
}
