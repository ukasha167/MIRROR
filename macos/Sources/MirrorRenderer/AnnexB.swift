import CoreMedia
import Foundation

/// One NAL unit inside a packet, without its start code.
struct NALUnit: Equatable {
    var offset: Int
    var length: Int
    var type: UInt8
    var end: Int { offset + length }
}

extension VideoCodec {
    /// Bytes in a NAL unit header. H.265 keeps the type in bits 1 to 6 of the first byte, H.264
    /// in bits 0 to 4.
    var nalHeaderLength: Int { self == .h265 ? 2 : 1 }
    func nalType(firstByte: UInt8) -> UInt8 { self == .h265 ? firstByte >> 1 & 0x3F : firstByte & 0x1F }
    /// VPS, SPS and PPS, or SPS and PPS.
    var parameterSetTypes: [UInt8] { self == .h265 ? [32, 33, 34] : [7, 8] }
}

/// Annex B byte streams, as MediaCodec writes them:
/// ```
/// 00 00 01      start code, often with one more 00 before it
/// <NAL unit>    never contains 00 00 00, 00 00 01 or 00 00 02, and never ends in 00
/// ```
/// VideoToolbox wants the length of each unit in place of the start code: 4 bytes, big-endian.
enum AnnexB {
    /// H.265 allows 600 slices in one picture.
    static let maxUnits = 1024

    static func units(in packet: PacketBuffer, codec: VideoCodec) throws(VideoPacketError) -> [NALUnit] {
        let (bytes, count) = (UnsafeRawPointer(packet.bytes), packet.count)
        var units: [NALUnit] = []
        guard var code = nextStartCode(bytes, from: 0, count),
              (0..<code).allSatisfy({ bytes.load(fromByteOffset: $0, as: UInt8.self) == 0 }) else {
            throw .noStartCode(bytes: count)
        }
        while code < count {
            let offset = code + 3
            let next = nextStartCode(bytes, from: offset, count) ?? count
            var end = next
            while end > offset, bytes.load(fromByteOffset: end - 1, as: UInt8.self) == 0 { end -= 1 }
            guard end - offset >= codec.nalHeaderLength else {
                throw .shortUnit(bytes: end - offset, expected: codec.nalHeaderLength)
            }
            guard units.count < maxUnits else { throw .tooManyUnits(limit: maxUnits) }
            let type = codec.nalType(firstByte: bytes.load(fromByteOffset: offset, as: UInt8.self))
            units.append(NALUnit(offset: offset, length: end - offset, type: type))
            code = next
        }
        return units
    }

    /// Looks at the byte where the 01 would be. Most values there rule out a start code at three
    /// positions at once, so this takes about a third of the time `memmem` needs.
    private static func nextStartCode(_ bytes: UnsafeRawPointer, from: Int, _ count: Int) -> Int? {
        func byte(_ at: Int) -> UInt8 { bytes.load(fromByteOffset: at, as: UInt8.self) }
        var at = from + 2
        while at < count {
            let value = byte(at)
            if value == 0 {
                at += 1
            } else if value == 1, byte(at - 1) == 0, byte(at - 2) == 0 {
                return at - 2
            } else {
                at += 3
            }
        }
        return nil
    }

    /// Puts a length before each of `units` and returns the buffer and range that hold them.
    ///
    /// With 4-byte start codes the lengths take their place in `packet` itself. A 3-byte start
    /// code leaves no room, so then the units are copied to a new buffer.
    static func lengthPrefixed(
        _ units: [NALUnit], in packet: PacketBuffer
    ) throws -> (buffer: PacketBuffer, range: Range<Int>) {
        guard let first = units.first, let last = units.last else { return (packet, 0..<0) }
        let inPlace = packet.message == nil && first.offset >= 4 && zip(units, units.dropFirst()).allSatisfy { $1.offset - $0.end == 4 }
        if inPlace {
            for unit in units { store(unit.length, packet.bytes + unit.offset - 4) }
            return (packet, first.offset - 4..<last.end)
        }
        let copy = try PacketBuffer(count: units.reduce(0) { $0 + 4 + $1.length })
        var at = 0
        for unit in units {
            store(unit.length, copy.bytes + at)
            memcpy(copy.bytes + at + 4, packet.bytes + unit.offset, unit.length)
            at += 4 + unit.length
        }
        return (copy, 0..<copy.count)
    }

    private static func store(_ length: Int, _ at: UnsafeMutableRawPointer) {
        at.storeBytes(of: UInt32(length).bigEndian, as: UInt32.self)
    }

    /// The format VideoToolbox needs, from the parameter sets among `units`.
    static func format(
        _ units: [NALUnit], in packet: PacketBuffer, codec: VideoCodec
    ) throws(VideoPacketError) -> CMFormatDescription {
        let sets = units.filter { codec.parameterSetTypes.contains($0.type) }
        guard codec.parameterSetTypes.allSatisfy({ type in sets.contains { $0.type == type } }) else {
            throw .missingParameterSets(codec: codec, found: units.map(\.type))
        }
        let pointers = sets.map { UnsafePointer((packet.bytes + $0.offset).assumingMemoryBound(to: UInt8.self)) }
        let sizes = sets.map(\.length)
        var format: CMFormatDescription?
        let status = codec == .h265
            ? CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                allocator: nil, parameterSetCount: sets.count, parameterSetPointers: pointers, parameterSetSizes: sizes,
                nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &format)
            : CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: nil, parameterSetCount: sets.count, parameterSetPointers: pointers, parameterSetSizes: sizes,
                nalUnitHeaderLength: 4, formatDescriptionOut: &format)
        guard status == noErr, let format else { throw .badParameterSets(status) }
        let size = CMVideoFormatDescriptionGetDimensions(format)
        let sides = 1...Int32(VideoWire.maxSide)
        guard sides.contains(size.width), sides.contains(size.height) else {
            throw .badSize(width: size.width, height: size.height)
        }
        return withColours(format)
    }

    /// Says BT.709 for a stream that does not name its colours. Otherwise VideoToolbox guesses
    /// from the size, and the colours of a small window would change as the user resizes it.
    private static func withColours(_ format: CMFormatDescription) -> CMFormatDescription {
        guard CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_YCbCrMatrix) == nil,
              var extensions = CMFormatDescriptionGetExtensions(format) as? [CFString: Any] else { return format }
        extensions[kCMFormatDescriptionExtension_ColorPrimaries] = kCMFormatDescriptionColorPrimaries_ITU_R_709_2
        extensions[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_ITU_R_709_2
        extensions[kCMFormatDescriptionExtension_YCbCrMatrix] = kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2
        let size = CMVideoFormatDescriptionGetDimensions(format)
        var tagged: CMFormatDescription?
        CMVideoFormatDescriptionCreate(
            allocator: nil, codecType: CMFormatDescriptionGetMediaSubType(format), width: size.width, height: size.height,
            extensions: extensions as CFDictionary, formatDescriptionOut: &tagged)
        return tagged ?? format
    }
}
