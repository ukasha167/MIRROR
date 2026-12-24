import CoreMedia
import CoreVideo
import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorRenderer

/// Real H.265 and H.264 clips through the socket, the reader and the Mac's decoder.
@Suite(.enabled(if: SyntheticVideo.isAvailable), .timeLimit(.minutes(1)))
struct VideoStreamTests {
    struct Shown: Equatable {
        var width: Int
        var height: Int
        var pts: Int64
        /// Whether the picture is the frame that was encoded, with nothing missing.
        var whole: Bool
    }

    final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var shownPictures: [Shown] = []
        private var lossCount = 0
        private var sizeList: [[Int]] = []
        private var end: (any Error)?
        /// Frame number of a PTS, to know what the picture should look like.
        private let index: [Int64: Int]

        init(_ clips: [SyntheticVideo]) {
            index = clips.reduce(into: [:]) { all, clip in
                for (i, frame) in clip.frames.enumerated() { all[Int64(frame.pts)] = i }
            }
        }

        func add(_ event: VideoStream.Event) {
            lock.withLock {
                switch event {
                case .opened, .keyFrame: break
                case .size(let width, let height): sizeList.append([width, height])
                case .picture(let picture, let pts): add(picture, pts)
                case .needsKeyFrame: lossCount += 1
                case .ended(let error): end = error
                }
            }
        }

        func add(_ picture: CVPixelBuffer, _ pts: CMTime) {
            let micros = pts.timescale == 1_000_000 ? pts.value : -1
            shownPictures.append(Shown(
                width: CVPixelBufferGetWidth(picture), height: CVPixelBufferGetHeight(picture), pts: micros,
                whole: index[micros].map { SyntheticVideo.isFrame($0, picture) } ?? false))
        }

        var shown: [Shown] { lock.withLock { shownPictures } }
        var losses: Int { lock.withLock { lossCount } }
        var sizes: [[Int]] { lock.withLock { sizeList } }
        var ended: (any Error)? { lock.withLock { end } }
    }

    private func expected(_ clip: SyntheticVideo, _ frames: Range<Int>? = nil) -> [Shown] {
        clip.frames[frames ?? 0..<clip.frames.count].map {
            Shown(width: clip.width, height: clip.height, pts: Int64($0.pts), whole: true)
        }
    }

    /// Plays `bytes` after a handshake, in awkward pieces, until the stream ends.
    private func play(_ codec: VideoCodec, _ bytes: Data, clips: [SyntheticVideo]) async throws -> Recorder {
        let (socket, writer) = try LoopbackSocketTests.pair()
        let recorder = Recorder(clips)
        let stream = VideoStream(source: socket) { recorder.add($0) }
        LoopbackSocketTests.write(SyntheticVideo.handshake(codec) + bytes, to: writer)
        stream.start()
        #expect(await eventually(20) { recorder.ended != nil })
        // The end is reported before the last pictures leave the decoder.
        var before = -1
        while before != recorder.shown.count {
            before = recorder.shown.count
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        return recorder
    }

    private func clip(_ codec: VideoCodec, width: Int = 640, height: Int = 480, count: Int = 12, at pts: UInt64 = 1_000_000)
        throws -> SyntheticVideo {
        try SyntheticVideo(codec: codec, width: width, height: height, count: count, firstPTS: pts)
    }

    @Test("Every frame comes out whole, at its size and time",
          arguments: [VideoCodec.h265, .h264], [SyntheticVideo.startCode4, SyntheticVideo.startCode3])
    func plain(codec: VideoCodec, startCode: Data) async throws {
        let clip = try clip(codec)
        let result = try await play(codec, clip.run(startCode: startCode), clips: [clip])
        #expect(result.shown == expected(clip))
        #expect(result.losses == 0)
        #expect(result.sizes == [[640, 480]])
        #expect(result.ended as? VideoStreamError == .ended(missing: 0))
    }

    @Test("Several NAL units per packet: parameter sets and SEI in front of the slices", arguments: [VideoCodec.h265, .h264])
    func manyUnits(codec: VideoCodec) async throws {
        let clip = try clip(codec)
        // User data SEI: type, payload type 5, 17 bytes (16 of UUID), stop bit.
        let sei = Data(codec == .h265 ? [0x4E, 0x01] : [0x06]) + Data([5, 17]) + Data(repeating: 0xAB, count: 17) + Data([0x80])
        var other = clip
        for i in other.frames.indices {
            other.frames[i].nals.insert(sei, at: 0)
            if other.frames[i].isKey { other.frames[i].nals = clip.parameterSets + other.frames[i].nals }
        }
        let result = try await play(codec, other.run(), clips: [clip])
        #expect(result.shown == expected(clip))
        #expect(result.losses == 0)
    }

    @Test("A new size and config mid-stream loses no frame of either", arguments: [VideoCodec.h265, .h264])
    func configChange(codec: VideoCodec) async throws {
        let clips = [try clip(codec), try clip(codec, width: 480, height: 800, at: 5_000_000), try clip(codec, at: 9_000_000)]
        let result = try await play(codec, clips.reduce(Data()) { $0 + $1.run() }, clips: clips)
        #expect(result.shown == clips.flatMap { expected($0) })
        #expect(result.losses == 0)
        #expect(result.sizes == [[640, 480], [480, 800], [640, 480]])
    }

    enum Damage: CaseIterable { case noise, noStartCode, truncated, empty, badConfig }

    @Test("A damaged frame and all that build on it stay hidden until the next key frame",
          arguments: [VideoCodec.h265, .h264], Damage.allCases)
    func damage(codec: VideoCodec, damage: Damage) async throws {
        let first = try clip(codec), second = try clip(codec, at: 5_000_000)
        var packets = first.packets()
        let frame = SyntheticVideo.annexB(first.frames[6].nals)
        let noise = Data((0..<400).map { UInt8(truncatingIfNeeded: $0 &* 97 | 1) })
        packets[6] = switch damage {
        case .noise: SyntheticVideo.packet(SyntheticVideo.annexB([frame[4..<6] + noise]), pts: first.frames[6].pts)
        case .noStartCode: SyntheticVideo.packet(noise, pts: first.frames[6].pts)
        case .truncated: SyntheticVideo.packet(frame.prefix(frame.count / 2), pts: first.frames[6].pts)
        case .empty: SyntheticVideo.packet(Data())
        case .badConfig: SyntheticVideo.packet(SyntheticVideo.annexB([noise]), config: true)
        }
        let bytes = packets.reduce(first.sizePacket + first.configPacket(), +) + second.run()
        let result = try await play(codec, bytes, clips: [first, second])
        let shown = result.shown
        // Pictures still in the decoder when the damage is found may be hidden too.
        let kept = shown.count - second.frames.count
        #expect((0...6).contains(kept))
        #expect(shown == expected(first, 0..<max(0, min(kept, 6))) + expected(second))
        #expect(result.losses > 0)
    }

    @Test("A stream that breaks off inside a frame shows every frame before it")
    func cutOff() async throws {
        let clip = try clip(.h265)
        let result = try await play(.h265, clip.run().dropLast(20), clips: [clip])
        #expect(result.shown == expected(clip, 0..<11))
        #expect(result.ended as? VideoStreamError == .ended(missing: 20))
    }

    @Test("An absurd length ends the stream with the reason")
    func absurdLength() async throws {
        let clip = try clip(.h265)
        let result = try await play(.h265, clip.run() + SyntheticVideo.header(length: .max), clips: [clip])
        #expect(result.shown == expected(clip))
        #expect(result.ended as? VideoStreamError == .packetTooLarge(size: .max))
    }

    @Test("The client passes pictures on and asks the phone for a key frame after a bad one")
    func client() async throws {
        let first = try clip(.h265), second = try clip(.h265, at: 5_000_000)
        let bytes = first.run() + SyntheticVideo.packet(Data([1, 2, 3])) + second.run()
        let phone = try FakePhone(video: true, stream: bytes)
        defer { phone.shutDown() }
        let recorder = Recorder([first, second])
        let client = ScrcpyStreamClient()
        client.onPixelBuffer = { picture, pts in recorder.add(.picture(picture, pts)) }
        client.onVideoDimensionsChanged = { recorder.add(.size(width: Int($0.width), height: Int($0.height))) }
        let config = NativeMirrorConfig(mode: .defaultDesk, serverPath: phone.server.path, soloApp: true)
        try await client.start(serial: "SER1", adbPath: phone.adbPath, options: config.streamOptions)
        #expect(await eventually { recorder.shown.suffix(second.frames.count) == expected(second)[...] })
        #expect(recorder.sizes == [[640, 480], [640, 480]])
        #expect(await eventually { phone.controlBytes.contains(ScrcpyControlEncoder.resetVideo()[0]) })
        client.stop()
    }
}
