import Foundation

/// Reads the fields of one payload in order. Numbers are big-endian and there is no padding.
///
/// | Field  | Bytes                                        |
/// | ------ | -------------------------------------------- |
/// | u8     | 0: value                                     |
/// | u16    | 0 to 1: value                                |
/// | u32    | 0 to 3: value                                |
/// | u64    | 0 to 7: value                                |
/// | bool   | 0: 0 or 1                                    |
/// | enum   | 0: a listed value                            |
/// | id     | 0 to 15: a UUID                              |
/// | string | 0 to 1: length n as u16, 2 to n + 1: UTF-8   |
/// | bytes  | 0 to 3: length n as u32, 4 to n + 3: content |
///
/// Bytes left after the last known field come from a newer minor version. Nothing reads them.
public struct PayloadReader: Sendable {
    private var rest: Data
    private let type: LinkMessageType

    public init(_ payload: Data, type: LinkMessageType) {
        rest = payload
        self.type = type
    }

    public mutating func u8(_ field: String) throws(LinkError) -> UInt8 {
        try integer(field)
    }

    public mutating func u16(_ field: String) throws(LinkError) -> UInt16 {
        try integer(field)
    }

    public mutating func u32(_ field: String) throws(LinkError) -> UInt32 {
        try integer(field)
    }

    public mutating func u64(_ field: String) throws(LinkError) -> UInt64 {
        try integer(field)
    }

    public mutating func bool(_ field: String) throws(LinkError) -> Bool {
        switch try u8(field) {
        case 0: return false
        case 1: return true
        case let value: throw .badBool(type, field: field, value: value)
        }
    }

    public mutating func enumeration<Value: RawRepresentable<UInt8>>(_ field: String) throws(LinkError) -> Value {
        let raw = try u8(field)
        guard let value = Value(rawValue: raw) else {
            throw .unknownValue(type, field: field, enumeration: "\(Value.self)", value: raw)
        }
        return value
    }

    public mutating func id(_ field: String) throws(LinkError) -> UUID {
        let bytes = try take(16, field)
        return UUID(uuid: bytes.withUnsafeBytes { $0.loadUnaligned(as: uuid_t.self) })
    }

    public mutating func string(_ field: String) throws(LinkError) -> String {
        let bytes = try take(Int(try u16(field)), field)
        guard let string = String(validating: bytes, as: UTF8.self) else {
            throw .invalidUTF8(type, field: field)
        }
        return string
    }

    /// Shares memory with the payload instead of copying it, so the first index is not 0.
    /// Use `startIndex`, or wrap the result in `Data(_:)` for a copy that starts at 0.
    public mutating func bytes(_ field: String) throws(LinkError) -> Data {
        try take(Int(try u32(field)), field)
    }

    private mutating func integer<Value: FixedWidthInteger>(_ field: String) throws(LinkError) -> Value {
        let bytes = try take(Value.bitWidth / 8, field)
        return bytes.withUnsafeBytes { Value(bigEndian: $0.loadUnaligned(as: Value.self)) }
    }

    private mutating func take(_ count: Int, _ field: String) throws(LinkError) -> Data {
        guard rest.count >= count else {
            throw .payloadTooShort(type, field: field, expected: count, actual: rest.count)
        }
        defer { rest = rest.dropFirst(count) }
        return rest.prefix(count)
    }
}
