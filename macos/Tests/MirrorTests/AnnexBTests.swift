import Foundation
import Testing
@testable import MirrorRenderer

/// Start codes and their replacement by lengths.
struct AnnexBTests {
    private let vps = Data([0x40, 0x01, 0x0C]), sps = Data([0x42, 0x01, 0x01]), slice = Data([0x26, 0x01, 0xAF, 0x55])

    private func buffer(_ data: Data) throws -> PacketBuffer {
        let buffer = try PacketBuffer(count: data.count)
        data.withUnsafeBytes { if let base = $0.baseAddress { memcpy(buffer.bytes, base, data.count) } }
        return buffer
    }

    /// The units with lengths, and whether they are still in the buffer they came in.
    private func convert(_ data: Data) throws -> (Data, inPlace: Bool) {
        let packet = try buffer(data)
        let (out, range) = try AnnexB.lengthPrefixed(AnnexB.units(in: packet, codec: .h265), in: packet)
        return (Data(bytes: out.bytes + range.lowerBound, count: range.count), out === packet)
    }

    private var expected: Data { [vps, sps, slice].reduce(Data()) { $0 + SyntheticVideo.be32(UInt32($1.count)) + $1 } }

    @Test("4-byte start codes become lengths in the same buffer")
    func fourBytes() throws {
        let (out, inPlace) = try convert(SyntheticVideo.annexB([vps, sps, slice]))
        #expect(out == expected && inPlace)
    }

    @Test("3-byte start codes, alone or mixed with 4-byte ones, give the same bytes")
    func threeBytes() throws {
        let (three, four) = (SyntheticVideo.startCode3, SyntheticVideo.startCode4)
        for codes in [[three, three, three], [four, three, four], [three, four, four], [four, four, three]] {
            let (out, _) = try convert(zip(codes, [vps, sps, slice]).reduce(Data()) { $0 + $1.0 + $1.1 })
            #expect(out == expected, "\(codes.map(\.count))")
        }
    }

    @Test("Zeros between and after units are padding, not data")
    func padding() throws {
        let zeros = Data(count: 5)
        let (out, _) = try convert(zeros + SyntheticVideo.annexB([vps]) + zeros + SyntheticVideo.annexB([sps, slice]) + zeros)
        #expect(out == expected)
    }

    @Test("Every start code is found among bytes that look like one")
    func lookalikes() throws {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            // Mostly 00, 01 and 02, so that nearly every search meets a 01 that is no start code.
            let noise = (0..<Int.random(in: 0...80, using: &random)).map { _ in UInt8.random(in: 0...2, using: &random) }
            let data = [0, 0, 1, 0x40, 1] + noise + [9, 9]
            let codes = (0..<data.count - 2).filter { Array(data[$0..<$0 + 3]) == [0, 0, 1] }
            let units = try? AnnexB.units(in: buffer(Data(data)), codec: .h265)
            // A code right behind another one leaves an empty unit, which is refused.
            if let units { #expect(units.map { $0.offset - 3 } == codes, "\(data)") }
        }
    }

    @Test("Types come from the right bits for each codec")
    func types() throws {
        let h265 = try buffer(SyntheticVideo.annexB([vps, sps, slice]))
        #expect(try AnnexB.units(in: h265, codec: .h265).map(\.type) == [32, 33, 19])
        let h264 = try buffer(SyntheticVideo.annexB([Data([0x67, 0x42]), Data([0x68, 0xCE]), Data([0x65, 0x88])]))
        #expect(try AnnexB.units(in: h264, codec: .h264).map(\.type) == [7, 8, 5])
    }

    @Test("Packets without a start code, with an empty unit or with too many units are refused")
    func malformed() throws {
        for bad in [Data(), Data([0]), Data(count: 4), Data([1, 2, 3, 4]), Data([9]) + SyntheticVideo.annexB([vps])] {
            let packet = try buffer(bad)
            #expect(throws: VideoPacketError.noStartCode(bytes: bad.count)) { try AnnexB.units(in: packet, codec: .h265) }
        }
        let empty = try buffer(SyntheticVideo.annexB([vps, Data(), slice]))
        #expect(throws: VideoPacketError.shortUnit(bytes: 0, expected: 2)) { try AnnexB.units(in: empty, codec: .h265) }
        let many = try buffer(SyntheticVideo.annexB(Array(repeating: vps, count: AnnexB.maxUnits + 1)))
        #expect(throws: VideoPacketError.tooManyUnits(limit: AnnexB.maxUnits)) { try AnnexB.units(in: many, codec: .h265) }
    }

    @Test("Random bytes never crash the splitter, and its units stay inside the packet")
    func fuzz() throws {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<5_000 {
            // Few distinct values, so start codes turn up often.
            let data = Data((0..<Int.random(in: 0...60, using: &random)).map { _ in [0, 0, 0, 1, 2, 0x26].randomElement(using: &random) ?? 0 })
            let packet = try buffer(data)
            guard let units = try? AnnexB.units(in: packet, codec: .h265) else { continue }
            #expect(units.allSatisfy { $0.offset >= 3 && $0.length >= 2 && $0.end <= data.count })
            let (out, range) = try AnnexB.lengthPrefixed(units, in: packet)
            #expect(range.lowerBound >= 0 && range.upperBound <= out.count)
            #expect(range.count == units.reduce(0) { $0 + 4 + $1.length })
        }
    }

    @Test("A config packet without all its parameter sets is refused")
    func format() throws {
        let packet = try buffer(SyntheticVideo.annexB([vps, sps]))
        let units = try AnnexB.units(in: packet, codec: .h265)
        #expect(throws: VideoPacketError.missingParameterSets(codec: .h265, found: [32, 33])) {
            _ = try AnnexB.format(units, in: packet, codec: .h265)
        }
    }
}
