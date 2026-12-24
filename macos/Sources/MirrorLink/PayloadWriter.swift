import Foundation

/// Writes one frame: the header, then the fields in order. `PayloadReader` shows the layout of
/// each field and `FrameReader` the layout of the header.
public struct PayloadWriter: Sendable {
    private var frame: Data
    private let type: LinkMessageType

    public init(_ type: LinkMessageType) {
        self.type = type
        frame = Data()
        append(type.rawValue)
        append(type.since > 0 ? FrameReader.optionalFlag : 0)
        append(UInt32(0)) // length, set by finish()
    }

    public mutating func u8(_ value: UInt8, _ field: String) throws(LinkError) {
        try integer(value)
    }

    public mutating func u16(_ value: UInt16, _ field: String) throws(LinkError) {
        try integer(value)
    }

    public mutating func u32(_ value: UInt32, _ field: String) throws(LinkError) {
        try integer(value)
    }

    public mutating func u64(_ value: UInt64, _ field: String) throws(LinkError) {
        try integer(value)
    }

    public mutating func bool(_ value: Bool, _ field: String) throws(LinkError) {
        try integer(UInt8(value ? 1 : 0))
    }

    public mutating func enumeration<Value: RawRepresentable<UInt8>>(_ value: Value, _ field: String) throws(LinkError) {
        try integer(value.rawValue)
    }

    public mutating func id(_ value: UUID, _ field: String) throws(LinkError) {
        try reserve(16)
        withUnsafeBytes(of: value.uuid) { frame.append(contentsOf: $0) }
    }

    public mutating func string(_ value: String, _ field: String) throws(LinkError) {
        let utf8 = Data(value.utf8)
        guard let length = UInt16(exactly: utf8.count) else {
            throw .stringTooLong(type, field: field, length: utf8.count, limit: Int(UInt16.max))
        }
        try reserve(2 + utf8.count)
        append(length)
        frame.append(utf8)
    }

    public mutating func bytes(_ value: Data, _ field: String) throws(LinkError) {
        // Every limit is far below 4 GiB, so a length that passes this check fits a u32.
        try reserve(4 + value.count)
        append(UInt32(value.count))
        frame.append(value)
    }

    /// The finished frame.
    public consuming func finish() -> Data {
        let length = UInt32(frame.count - FrameReader.headerSize)
        withUnsafeBytes(of: length.bigEndian) { frame.replaceSubrange(4..<8, with: $0) }
        return frame
    }

    private mutating func integer(_ value: some FixedWidthInteger) throws(LinkError) {
        try reserve(value.bitWidth / 8)
        append(value)
    }

    /// Checks the limit before the frame grows.
    private mutating func reserve(_ count: Int) throws(LinkError) {
        let length = frame.count - FrameReader.headerSize + count
        guard length <= type.writeLimit else {
            throw .payloadTooLarge(type: type.rawValue, length: length, limit: type.writeLimit)
        }
        // Data doubles its memory as it grows. For a video frame, ask for the exact size.
        if count > 4096 { frame.reserveCapacity(frame.count + count) }
    }

    private mutating func append(_ value: some FixedWidthInteger) {
        withUnsafeBytes(of: value.bigEndian) { frame.append(contentsOf: $0) }
    }
}
