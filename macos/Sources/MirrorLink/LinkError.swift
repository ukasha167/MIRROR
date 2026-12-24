import Foundation

/// Why a frame was refused. Each case holds what arrived and what was expected.
public enum LinkError: Error, Equatable, Sendable {
    case unknownType(UInt16)
    case wrongSide(LinkMessageType, expected: LinkSide)
    /// `open` is nil before `Welcome`.
    case wrongChannel(LinkMessageType, open: Channel?)
    case payloadTooLarge(type: UInt16, length: Int, limit: Int)
    case payloadTooShort(LinkMessageType, field: String, expected: Int, actual: Int)
    case badBool(LinkMessageType, field: String, value: UInt8)
    case unknownValue(LinkMessageType, field: String, enumeration: String, value: UInt8)
    case invalidUTF8(LinkMessageType, field: String)
    /// Only when writing: the field's length does not fit its length prefix.
    case stringTooLong(LinkMessageType, field: String, length: Int, limit: Int)
    case closedInsideFrame(expected: Int, actual: Int)
}

extension LinkError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unknownType(let type):
            "Unknown message type \(type) without the optional flag. Expected a type from protocol version \(LinkVersion.major).\(LinkVersion.minor)."
        case .wrongSide(let type, let expected):
            "\(name(type)) arrived from the wrong side. Only the \(type.sender) sends it, and this reader expects messages from the \(expected)."
        case .wrongChannel(let type, nil):
            "\(name(type)) arrived before Welcome. Expected Hello, Welcome or Failure."
        case .wrongChannel(let type, let open?):
            "\(name(type)) arrived on the \(open) channel. Expected it on \(type.channel.map { "\($0)" } ?? "any")."
        case .payloadTooLarge(let type, let length, let limit):
            "Message type \(type) has a payload of \(length) bytes. Expected at most \(limit)."
        case .payloadTooShort(let type, let field, let expected, let actual):
            "\(name(type)) is too short: field \(field) needs \(expected) bytes and \(actual) are left."
        case .badBool(let type, let field, let value):
            "\(name(type)) has \(value) in field \(field). Expected 0 or 1."
        case .unknownValue(let type, let field, let enumeration, let value):
            "\(name(type)) has \(value) in field \(field). Expected a known \(enumeration)."
        case .invalidUTF8(let type, let field):
            "\(name(type)) has bytes in field \(field) that are not UTF-8."
        case .stringTooLong(let type, let field, let length, let limit):
            "\(name(type)) cannot hold \(length) bytes in field \(field). Expected at most \(limit)."
        case .closedInsideFrame(let expected, let actual):
            "The connection closed inside a frame, after \(actual) of \(expected) bytes."
        }
    }

    private func name(_ type: LinkMessageType) -> String {
        "\(type) (type \(type.rawValue))"
    }
}
