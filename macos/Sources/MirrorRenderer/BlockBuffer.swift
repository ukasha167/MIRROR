import CoreMedia
import Foundation

/// Hands frames to VideoToolbox without copying them.
extension AnnexB {
    /// `units` with their lengths in front, as a block buffer that keeps the memory alive.
    static func blockBuffer(_ units: [NALUnit], in packet: PacketBuffer) throws -> CMBlockBuffer {
        if let message = packet.message { return try linked(units, in: packet, of: message) }
        let (data, range) = try lengthPrefixed(units, in: packet)
        var block: CMBlockBuffer?
        try check(CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: data.bytes, blockLength: data.count, blockAllocator: kCFAllocatorMalloc,
            customBlockSource: nil, offsetToData: range.lowerBound, dataLength: range.count, flags: 0,
            blockBufferOut: &block))
        guard let block else { throw VideoPacketError.videoToolbox(step: step, noErr) }
        // The block buffer frees the memory from here on.
        data.handOver()
        return block
    }

    private static let step = "wrapping a frame"

    /// A chain of small blocks with the lengths and blocks that point into the message, which is
    /// not changed: length 1, unit 1, length 2, unit 2 and so on.
    private static func linked(_ units: [NALUnit], in packet: PacketBuffer, of message: NSData) throws -> CMBlockBuffer {
        var made: CMBlockBuffer?
        try check(CMBlockBufferCreateEmpty(
            allocator: nil, capacity: UInt32(units.count * 2), flags: 0, blockBufferOut: &made))
        guard let block = made else { throw VideoPacketError.videoToolbox(step: step, noErr) }
        for unit in units {
            let at = CMBlockBufferGetDataLength(block)
            try check(CMBlockBufferAppendMemoryBlock(
                block, memoryBlock: nil, length: 4, blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
                dataLength: 4, flags: kCMBlockBufferAssureMemoryNowFlag))
            var length = UInt32(unit.length).bigEndian
            try check(CMBlockBufferReplaceDataBytes(
                with: &length, blockBuffer: block, offsetIntoDestination: at, dataLength: 4))
            var source = CMBlockBufferCustomBlockSource(
                version: kCMBlockBufferCustomBlockSourceVersion, AllocateBlock: nil,
                FreeBlock: { message, _, _ in
                    if let message { Unmanaged<NSData>.fromOpaque(message).release() }
                },
                refCon: Unmanaged.passRetained(message).toOpaque())
            try check(CMBlockBufferAppendMemoryBlock(
                block, memoryBlock: packet.bytes + unit.offset, length: unit.length, blockAllocator: nil,
                customBlockSource: &source, offsetToData: 0, dataLength: unit.length, flags: 0))
        }
        return block
    }

    private static func check(_ status: OSStatus) throws(VideoPacketError) {
        guard status == noErr else { throw .videoToolbox(step: step, status) }
    }
}
