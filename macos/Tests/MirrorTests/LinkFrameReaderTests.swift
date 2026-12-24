import Foundation
import Testing
@testable import MirrorLink

@Suite("Link frame reader")
struct LinkFrameReaderTests {
    private static let unknown: UInt16 = 999

    @Test("One byte at a time", arguments: LinkMessageType.allCases)
    func singleBytes(type: LinkMessageType) throws {
        let frame = Golden.frame(type)
        var reader = FrameReader(for: type)
        for (index, byte) in frame.enumerated() {
            let messages = try reader.all(in: Data([byte]))
            #expect(messages.count == (index == frame.count - 1 ? 1 : 0))
            if let message = messages.first { #expect(try message.frame() == frame) }
        }
        try reader.finish()
    }

    @Test("Two frames split at every position", arguments: LinkMessageType.allCases)
    func everySplit(type: LinkMessageType) throws {
        let frames = Golden.frame(type) + Golden.frame(type)
        let message = try #require(try readOne(type))
        for position in 0...frames.count {
            var reader = FrameReader(for: type)
            // The second part keeps its indices, so this also covers a chunk that does not start at 0.
            let messages = try reader.all(in: frames.prefix(position)) + reader.all(in: frames.dropFirst(position))
            #expect(messages == [message, message], "split at \(position)")
        }
    }

    @Test("A payload at the limit is read, one byte more is refused from the header alone", arguments: [
        (LinkMessageType.hello, 4096), (.ping, 1_048_576), (.videoFrame, 8_388_608), (.audioPacket, 65536),
    ])
    func limits(type: LinkMessageType, limit: Int) throws {
        #expect(try readOne(type, Golden.padded(type, to: limit)) == readOne(type))
        #expect(throws: LinkError.payloadTooLarge(type: type.rawValue, length: limit + 1, limit: limit)) {
            try readOne(type, rawFrame(type.rawValue, length: UInt32(limit + 1)))
        }
    }

    @Test("The largest u32 is refused, also for a type that may be skipped")
    func largestLength() {
        let error = LinkError.payloadTooLarge(type: Self.unknown, length: 0xffff_ffff, limit: 1_048_576)
        #expect(throws: error) { try readOne(.ping, rawFrame(Self.unknown, flags: 1, length: .max)) }
    }

    @Test("A large frame in network-size chunks keeps its content")
    func largeFrame() throws {
        let content = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let frame = try VideoFrame(timeUs: 1, keyFrame: true, data: content).frame()
        var reader = FrameReader(for: .videoFrame)
        var messages: [LinkMessage] = []
        for start in stride(from: 0, to: frame.count, by: 16384) {
            messages += try reader.all(in: frame[start..<min(start + 16384, frame.count)])
        }
        #expect(messages == [.videoFrame(VideoFrame(timeUs: 1, keyFrame: true, data: content))])
    }

    @Test("The reader says how much is missing, and never more than a checked header allows")
    func missing() throws {
        var reader = FrameReader(for: .videoFrame)
        #expect(reader.missing == 8)
        let frame = Golden.padded(.videoFrame, to: 5000)
        #expect(try reader.all(in: frame.prefix(3)).isEmpty && reader.missing == 5)
        #expect(try reader.all(in: frame[3..<8]).isEmpty && reader.missing == 5000)
        #expect(try reader.all(in: frame[8..<1008]).isEmpty && reader.missing == 4000)
        #expect(try reader.all(in: frame[1008...]).count == 1 && reader.missing == 8)
        #expect(try reader.all(in: rawFrame(Self.unknown, flags: 1, length: 70)).isEmpty && reader.missing == 70)
        #expect(try reader.all(in: Data(count: 70)).isEmpty && reader.missing == 8)
        #expect(throws: LinkError.self) { try reader.all(in: rawFrame(33, length: .max)) }
        #expect(reader.missing == 8)
    }

    @Test("An unknown type is skipped only with the optional flag")
    func unknownType() throws {
        let ping = try #require(try readOne(.ping))
        let skipped = rawFrame(Self.unknown, flags: 1, payload: Data(count: 50)) + rawFrame(Self.unknown, flags: 1)
        let stream = skipped + Golden.frame(.ping)
        for size in [1, 7, 60, stream.count] {
            var reader = FrameReader(for: .ping)
            var messages: [LinkMessage] = []
            for start in stride(from: 0, to: stream.count, by: size) {
                messages += try reader.all(in: stream[start..<min(start + size, stream.count)])
            }
            #expect(messages == [ping])
        }
        // Only bit 0 means optional.
        for flags in [UInt16(0), 0xfffe] {
            #expect(throws: LinkError.unknownType(Self.unknown)) {
                try readOne(.ping, rawFrame(Self.unknown, flags: flags))
            }
        }
    }

    @Test("A message from the wrong side is an error")
    func wrongSide() {
        var reader = FrameReader(from: .phone)
        reader.open(.control)
        #expect(throws: LinkError.wrongSide(.ping, expected: .phone)) { try reader.all(in: Golden.frame(.ping)) }
    }

    @Test("A message on the wrong channel or before Welcome is an error, with or without the flag")
    func wrongChannel() {
        for flags in [UInt16(0), 1] {
            let ping = rawFrame(4, flags: flags, payload: Golden.payload(.ping))
            var early = FrameReader(from: .mac)
            #expect(throws: LinkError.wrongChannel(.ping, open: nil)) { try early.all(in: ping) }
            var video = FrameReader(from: .mac)
            video.open(.video)
            #expect(throws: LinkError.wrongChannel(.ping, open: .video)) { try video.all(in: ping) }
        }
    }

    @Test("Failure is accepted on every channel", arguments: Channel.allCases)
    func failureOnEveryChannel(channel: Channel) throws {
        var reader = FrameReader(from: .phone)
        reader.open(channel)
        #expect(try reader.all(in: Golden.frame(.failure)).count == 1)
    }

    @Test("What follows Welcome in the same chunk is read with the channel's limit")
    func openBetweenMessages() throws {
        var chunk = Golden.frame(.welcome) + Golden.padded(.videoFrame, to: 5000)
        var reader = FrameReader(from: .phone)
        #expect(try reader.next(from: &chunk) == readOne(.welcome))
        reader.open(.video)
        #expect(try reader.next(from: &chunk) == readOne(.videoFrame))
        #expect(try reader.next(from: &chunk) == nil)
    }

    @Test("After an error the reader stays closed")
    func staysFailed() {
        var reader = FrameReader(for: .ping)
        let error = LinkError.unknownType(Self.unknown)
        #expect(throws: error) { try reader.all(in: rawFrame(Self.unknown)) }
        #expect(throws: error) { try reader.all(in: Golden.frame(.ping)) }
        #expect(throws: error) { try reader.finish() }
    }

    @Test("A connection that closes inside a frame is an error")
    func closedInsideFrame() throws {
        for (size, expected, actual) in [(3, 8, 3), (8, 12, 0), (12, 12, 4)] {
            var reader = FrameReader(for: .ping)
            #expect(try reader.all(in: Golden.frame(.ping).prefix(size)).isEmpty)
            #expect(throws: LinkError.closedInsideFrame(expected: expected, actual: actual)) { try reader.finish() }
        }
    }

    @Test("Error texts say what arrived and what was expected")
    func errorTexts() {
        #expect(LinkError.payloadTooShort(.videoFrame, field: "data", expected: 5, actual: 3).localizedDescription
            == "videoFrame (type 33) is too short: field data needs 5 bytes and 3 are left.")
        #expect(LinkError.wrongChannel(.ping, open: .video).localizedDescription
            == "ping (type 4) arrived on the video channel. Expected it on control.")
    }

    /// Damaged frames give a message or a `LinkError`. A crash ends the test run.
    @Test("Random damage never crashes the reader")
    func fuzz() throws {
        var random = SeededGenerator(state: 20_261_224)
        var messages = 0
        var errors = 0
        for _ in 0..<20_000 {
            let type = try #require(LinkMessageType.allCases.randomElement(using: &random))
            var bytes = Golden.frame(type) + Golden.frame(type)
            for _ in 0..<Int.random(in: 0...3, using: &random) {
                bytes[Int.random(in: 0..<bytes.count, using: &random)] = UInt8.random(in: 0...255, using: &random)
            }
            var reader = FrameReader(for: type)
            do throws(LinkError) {
                while !bytes.isEmpty {
                    let size = Int.random(in: 1...bytes.count, using: &random)
                    for message in try reader.all(in: bytes.prefix(size)) {
                        _ = try message.frame()
                        messages += 1
                    }
                    bytes = bytes.dropFirst(size)
                }
                try reader.finish()
            } catch {
                errors += 1
            }
        }
        #expect(messages > 1000 && errors > 1000)
    }
}

/// SplitMix64. The same seed gives the same numbers on every run.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}
