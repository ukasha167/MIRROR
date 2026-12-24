import CoreMedia
import Foundation
import MirrorLink
import Testing
@testable import MirrorRenderer

extension SyntheticVideo {
    /// The clip as the link carries it.
    var linkConfig: VideoConfig {
        VideoConfig(codec: codec == .h265 ? .h265 : .h264, width: UInt16(width), height: UInt16(height),
                    parameterSets: Self.annexB(parameterSets))
    }
    func linkFrames(startCode: Data = startCode4) -> [VideoFrame] {
        frames.map { VideoFrame(timeUs: $0.pts, keyFrame: $0.isKey, data: Self.annexB($0.nals, startCode: startCode)) }
    }
}

/// A player with a recorder and a loudspeaker that makes no sound.
struct PlayerSetUp: @unchecked Sendable {
    let player: LinkMediaPlayer
    let playback: AudioPlayback
    let output: AudioPlaybackTests.FakeOutput
    let recorder: VideoStreamTests.Recorder
    let events = LinkBox<[LinkMediaPlayer.Event]>([])

    init(_ clips: [SyntheticVideo] = []) {
        var made: AudioPlaybackTests.FakeOutput?
        let playback = AudioPlayback { ring in
            let output = AudioPlaybackTests.FakeOutput(ring: ring)
            made = output
            return output
        }
        output = made!
        self.playback = playback
        let recorder = VideoStreamTests.Recorder(clips)
        self.recorder = recorder
        player = LinkMediaPlayer(
            playback: playback, keyFrameInterval: .seconds(60),
            onPicture: { recorder.add(.picture($0, $1)) }, onEvent: { [events] event in events.edit { $0.append(event) } })
    }

    func play(_ clip: SyntheticVideo, startCode: Data = SyntheticVideo.startCode4) {
        player.videoConfig(clip.linkConfig)
        clip.linkFrames(startCode: startCode).forEach(player.videoFrame)
    }

    /// Times of the shown pictures. Fails when one of them is not the frame that was encoded.
    func shown(_ count: Int) async -> [Int64] {
        _ = await eventually { recorder.shown.count >= count }
        try? await Task.sleep(for: .milliseconds(100)) // for a picture too many
        #expect(recorder.shown.count { !$0.whole } == 0)
        return recorder.shown.map(\.pts)
    }
}

@Suite("Link media player", .enabled(if: SyntheticVideo.isAvailable), .timeLimit(.minutes(1)))
struct LinkMediaPlayerTests {
    private func clip(_ codec: MirrorRenderer.VideoCodec = .h265, width: Int = 640, height: Int = 480, at pts: UInt64 = 1_000_000)
        throws -> SyntheticVideo {
        try SyntheticVideo(codec: codec, width: width, height: height, count: 12, firstPTS: pts)
    }

    private func times(_ clip: SyntheticVideo) -> [Int64] { clip.frames.map { Int64($0.pts) } }

    @Test("A configuration, a key frame and what follows give whole pictures",
          arguments: [MirrorRenderer.VideoCodec.h265, .h264], [SyntheticVideo.startCode4, SyntheticVideo.startCode3])
    func plain(codec: MirrorRenderer.VideoCodec, startCode: Data) async throws {
        let clip = try clip(codec)
        let set = PlayerSetUp([clip])
        set.play(clip, startCode: startCode)
        #expect(await set.shown(12) == times(clip))
        #expect(set.events.value == [.size(width: 640, height: 480)])
    }

    @Test("Frames are decoded where they are: no copy, and the message stays as it was")
    func noCopy() async throws {
        let clip = try clip()
        // As the reader delivers it: part of a larger payload.
        let payload = Data(count: 13) + clip.linkFrames()[0].data
        let data = payload.dropFirst(13)
        let packet = PacketBuffer(sharing: data)
        #expect(data.withUnsafeBytes { $0.baseAddress } == UnsafeRawPointer(packet.bytes))
        let units = try AnnexB.units(in: packet, codec: .h265)
        let block = try AnnexB.blockBuffer(units, in: packet)
        #expect(try block.dataBytes() == clip.frames[0].nals.reduce(Data()) { $0 + SyntheticVideo.be32(UInt32($1.count)) + $1 })
        var start: UnsafeMutablePointer<CChar>?
        CMBlockBufferGetDataPointer(block, atOffset: 4, lengthAtOffsetOut: nil, totalLengthOut: nil, dataPointerOut: &start)
        #expect(start.map { UnsafeRawPointer($0) } == UnsafeRawPointer(packet.bytes + 4))
        #expect(payload == Data(count: 13) + clip.linkFrames()[0].data)
    }

    @Test("Another size and another codec lose no frame of either")
    func configChange() async throws {
        let clips = [try clip(), try clip(width: 480, height: 800, at: 5_000_000), try clip(.h264, at: 9_000_000)]
        let set = PlayerSetUp(clips)
        clips.forEach { set.play($0) }
        #expect(await set.shown(36) == clips.flatMap(times))
        #expect(set.events.value == [.size(width: 640, height: 480), .size(width: 480, height: 800), .size(width: 640, height: 480)])
    }

    @Test("A bad frame asks for one key frame, and nothing that builds on it is shown", arguments: [true, false])
    func badFrame(isMissing: Bool) async throws {
        let first = try clip(), second = try clip(at: 5_000_000)
        let set = PlayerSetUp([first, second])
        var frames = first.linkFrames()
        frames[6].data = isMissing ? Data() : Data([1, 2, 3])
        set.player.videoConfig(first.linkConfig)
        frames.forEach(set.player.videoFrame)
        #expect(set.events.value == [.size(width: 640, height: 480), .needsKeyFrame])
        second.linkFrames().forEach(set.player.videoFrame)
        let shown = await set.shown(13)
        #expect(shown.suffix(12) == times(second)[...])
        #expect(shown.count <= 18 && Array(shown.dropLast(12)) == Array(times(first).prefix(shown.count - 12)))
        #expect(set.events.value.count { $0 == .needsKeyFrame } == 1)
    }

    @Test("Frames without a configuration, absurd times and sizes end nothing")
    func hostile() async throws {
        let clip = try clip()
        let set = PlayerSetUp([clip])
        set.player.videoFrame(VideoFrame(timeUs: .max, keyFrame: true, data: Data([0, 0, 0, 1])))
        set.player.videoConfig(VideoConfig(codec: .h265, width: 0, height: .max, parameterSets: Data()))
        set.player.videoFrame(VideoFrame(timeUs: .max, keyFrame: true, data: clip.linkFrames()[0].data))
        set.play(clip)
        #expect(await set.shown(12) == times(clip))
        set.player.close()
        set.play(clip)
        #expect(await set.shown(12).count == 12)
    }
}

@Suite("Link sound")
struct LinkSoundTests {
    private let set = PlayerSetUp()
    private let pcm = AudioConfig(codec: .pcm, sampleRate: 48_000, channels: 2, setup: Data())

    /// 20 ms. The link delivers a part of a larger payload.
    private func packet(_ sample: Int16) -> AudioPacket {
        let bytes = (0..<1920).reduce(into: Data(count: 12)) { data, _ in
            withUnsafeBytes(of: sample.littleEndian) { data += $0 }
        }
        return AudioPacket(timeUs: 0, data: bytes.dropFirst(12))
    }

    private var calls: [String] {
        self.set.playback.settle()
        return self.set.output.calls
    }

    @Test("Silence stops the output, and the next sound starts it with its first sample")
    func silence() {
        set.player.audioConfig(pcm)
        for _ in 0..<5 { set.player.audioPacket(packet(0)) }
        #expect(calls == [])
        for _ in 0..<5 { set.player.audioPacket(packet(700)) }
        #expect(calls == ["start"])
        // The phone sends 1 s of silence and then nothing.
        for _ in 0..<50 { set.player.audioPacket(packet(0)) }
        #expect(calls == ["start", "stop"])
        for _ in 0..<5 { set.player.audioPacket(packet(900)) }
        #expect(calls == ["start", "stop", "start"])
        #expect(set.output.play(10) == Array(repeating: 900, count: 10))
        #expect(set.events.value == [])
    }

    @Test("A sound that breaks off does not leave the output running")
    func brokenOff() {
        set.player.audioConfig(pcm)
        set.player.audioPacket(packet(700))
        set.player.restSound()
        #expect(calls == ["start", "stop"])
        set.player.restSound()
        // The session is on another network: its stream starts again.
        set.player.audioConfig(pcm)
        #expect(calls == ["start", "stop"])
        set.player.audioPacket(packet(700))
        #expect(calls == ["start", "stop", "start"])
    }

    @Test("Sound the Mac cannot play is refused with a reason, not played as noise",
          arguments: [AudioConfig(codec: .none, sampleRate: 0, channels: 0, setup: Data()),
                      AudioConfig(codec: .opus, sampleRate: 48_000, channels: 2, setup: Data()),
                      AudioConfig(codec: .pcm, sampleRate: 44_100, channels: 2, setup: Data())])
    func refused(config: AudioConfig) {
        set.player.audioConfig(config)
        set.player.audioPacket(packet(700))
        #expect(calls == [])
        guard case .noSound? = set.events.value.first else { return #expect(Bool(false), "no reason given") }
    }
}
