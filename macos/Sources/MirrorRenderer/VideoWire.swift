import Foundation

/// Codecs Mirror asks the phone for. M1 and later decode both in hardware.
public enum VideoCodec: String, Sendable, Codable {
    case h265, h264

    /// The id on the wire is the name in ASCII: `0x68323635` is "h265".
    init?(wireID: UInt32) {
        self.init(rawValue: String(decoding: withUnsafeBytes(of: wireID.bigEndian, Array.init), as: UTF8.self))
    }
}

enum VideoWire {
    /// Longest side accepted, in pixels.
    static let maxSide = 8192
    /// Largest packet accepted. An uncompressed 4K picture is 12 MB, so no real frame comes near.
    static let maxPacket: UInt32 = 16 << 20
}

/// The bytes of one packet, in the one buffer they were read into.
final class PacketBuffer {
    let bytes: UnsafeMutableRawPointer
    let count: Int
    private var owned = true
    /// Set when the bytes belong to a message that others may hold too. Nobody writes to them then.
    let message: NSData?

    init(count: Int) throws(VideoStreamError) {
        guard let bytes = malloc(max(count, 1)) else { throw .outOfMemory(bytes: count) }
        self.bytes = bytes
        self.count = count
        message = nil
    }

    /// The bytes of `data` where they are, without a copy.
    init(sharing data: Data) {
        // NSData promises that its pointer stays valid as long as the object lives. Data does not.
        // An empty one may have no pointer, so it gets a byte that nobody reads.
        let message = (data.isEmpty ? Data(count: 1) : data) as NSData
        self.message = message
        bytes = UnsafeMutableRawPointer(mutating: message.bytes)
        count = data.count
        owned = false
    }

    /// Call once something else has taken over the job of calling `free`.
    func handOver() { owned = false }

    deinit { if owned { free(bytes) } }
}

struct VideoPacket {
    var pts: UInt64
    var isConfig: Bool
    var isKey: Bool
    var payload: PacketBuffer
}

/// Reads scrcpy's video socket, blocking until each item is complete.
///
/// Layout, big-endian. The dummy byte that opens the first socket is read before this.
/// ```
/// once:        [0..<64]  device name, UTF-8, padded with NUL
///              [64..<68] codec id. 0 or 1 means the phone sends no video.
/// then either: a size packet, 12 bytes
///              [0..<4]   bit 31 set, bit 0 set when the Mac asked for the new size
///              [4..<8]   width
///              [8..<12]  height
/// or:          a media packet, 12 bytes and the payload
///              [0..<8]   bit 63 clear, bit 62 config, bit 61 key frame, bits 0 to 60 PTS in µs
///              [8..<12]  payload size
///              [12...]   payload: NAL units with Annex B start codes
/// ```
final class VideoReader {
    enum Item {
        case size(width: Int, height: Int)
        case packet(VideoPacket)
    }

    static let nameLength = 64
    static let headerLength = 12

    private let source: any VideoByteSource
    private let head = UnsafeMutableRawPointer.allocate(byteCount: 68, alignment: 8)

    init(source: any VideoByteSource) { self.source = source }

    deinit { head.deallocate() }

    func handshake() throws -> (deviceName: String, codec: VideoCodec) {
        try source.read(Self.nameLength + 4, into: head)
        let name = UnsafeRawBufferPointer(start: head, count: Self.nameLength).prefix { $0 != 0 }
        let id = u32(at: Self.nameLength)
        guard id > 1 else { throw VideoStreamError.videoRefused(id: id) }
        guard let codec = VideoCodec(wireID: id) else { throw VideoStreamError.unknownCodec(id: id) }
        return (String(decoding: name, as: UTF8.self), codec)
    }

    func next() throws -> Item {
        do {
            try source.read(Self.headerLength, into: head)
        } catch VideoStreamError.ended(missing: Self.headerLength) {
            // Closed between two items: nothing is missing.
            throw VideoStreamError.ended(missing: 0)
        }
        let flags = u32(at: 0)
        if flags & 1 << 31 != 0 {
            let (width, height) = (u32(at: 4), u32(at: 8))
            let sides = 1...UInt32(VideoWire.maxSide)
            guard sides.contains(width), sides.contains(height) else {
                throw VideoStreamError.badSize(width: width, height: height)
            }
            return .size(width: Int(width), height: Int(height))
        }
        let pts = UInt64(flags & 0x1FFF_FFFF) << 32 | UInt64(u32(at: 4))
        let size = u32(at: 8)
        guard size <= VideoWire.maxPacket else { throw VideoStreamError.packetTooLarge(size: size) }
        let payload = try PacketBuffer(count: Int(size))
        try source.read(payload.count, into: payload.bytes)
        return .packet(VideoPacket(pts: pts, isConfig: flags & 1 << 30 != 0, isKey: flags & 1 << 29 != 0, payload: payload))
    }

    private func u32(at offset: Int) -> UInt32 { UInt32(bigEndian: head.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
}
