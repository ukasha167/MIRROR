import Foundation

/// Turns chunks of any size from one connection into messages.
///
/// Frame layout, big-endian:
///
/// | Bytes  | Field   | Size | Meaning                                            |
/// | ------ | ------- | ---- | -------------------------------------------------- |
/// | 0 to 1 | type    | u16  | `LinkMessageType`                                  |
/// | 2 to 3 | flags   | u16  | Bit 0: skip this message when its type is unknown  |
/// | 4 to 7 | length  | u32  | Bytes of payload that follow                       |
/// | 8 on   | payload |      | `PayloadReader` shows the fields                   |
///
/// The header is checked in this order before any memory is reserved for the payload: length,
/// type, side, channel. After an error the reader gives the same error again: close the connection.
public struct FrameReader: Sendable {
    static let headerSize = 8
    private static let optionalFlag: UInt16 = 1

    private enum State {
        case header
        case payload(LinkMessageType, length: Int)
        case skipping(Int)
    }

    private let sender: LinkSide
    /// Nil until `open(_:)`.
    private var channel: Channel?
    private var state = State.header
    /// The bytes so far of the header or the payload.
    private var buffer = Data()
    private var failure: LinkError?

    /// `sender` is the other side, whose messages arrive here.
    public init(from sender: LinkSide) {
        self.sender = sender
    }

    /// Call this when `Welcome` was received or sent. Until then only `Hello`, `Welcome` and
    /// `Failure` are accepted, with the small limit. `next(from:)` stops after each message, so
    /// what follows `Welcome` in the same chunk is read with the new limit.
    public mutating func open(_ channel: Channel) {
        self.channel = channel
    }

    /// Takes bytes from the front of `chunk` until one message is complete. Call it again with the
    /// same chunk until it returns nil, which means that the chunk is used up.
    public mutating func next(from chunk: inout Data) throws(LinkError) -> LinkMessage? {
        if let failure { throw failure }
        do {
            return try read(from: &chunk)
        } catch {
            failure = error
            buffer = Data()
            throw error
        }
    }

    /// How many bytes the present header, payload or skipped payload still needs, at least 1. Nothing
    /// can be read before they are here. Outside a header it is at most the limit of the channel.
    public var missing: Int {
        switch state {
        case .header: Self.headerSize - buffer.count
        case .payload(_, let length): length - buffer.count
        case .skipping(let left): left
        }
    }

    /// Call this when the connection closes. Throws when it closed inside a frame.
    public func finish() throws(LinkError) {
        if let failure { throw failure }
        switch state {
        case .header where buffer.isEmpty: return
        case .header: throw .closedInsideFrame(expected: Self.headerSize, actual: buffer.count)
        case .payload(_, let length): throw .closedInsideFrame(expected: length, actual: buffer.count)
        case .skipping(let left): throw .closedInsideFrame(expected: left, actual: 0)
        }
    }

    private mutating func read(from chunk: inout Data) throws(LinkError) -> LinkMessage? {
        while true {
            switch state {
            case .header:
                guard let header = take(Self.headerSize, from: &chunk) else { return nil }
                state = try parse(header)
            case .payload(let type, let length):
                guard let payload = take(length, from: &chunk) else { return nil }
                var reader = PayloadReader(payload, type: type)
                state = .header
                return try LinkMessage(type, from: &reader)
            case .skipping(let left):
                let count = min(left, chunk.count)
                chunk = chunk.dropFirst(count)
                state = count == left ? .header : .skipping(left - count)
                if count < left { return nil }
            }
        }
    }

    /// The next `size` bytes, or nil when they are not all here. Then it keeps what the chunk has.
    /// The header check has to come first: this reserves `size` bytes.
    private mutating func take(_ size: Int, from chunk: inout Data) -> Data? {
        if buffer.isEmpty, chunk.count >= size {
            // Slices share the chunk's memory, so nothing is copied.
            defer { chunk = chunk.dropFirst(size) }
            return chunk.prefix(size)
        }
        guard !chunk.isEmpty else { return nil }
        if buffer.isEmpty { buffer.reserveCapacity(size) }
        let part = chunk.prefix(size - buffer.count)
        buffer.append(part)
        chunk = chunk.dropFirst(part.count)
        guard buffer.count == size else { return nil }
        defer { buffer = Data() }
        return buffer
    }

    private func parse(_ bytes: Data) throws(LinkError) -> State {
        let header = bytes.withUnsafeBytes { UInt64(bigEndian: $0.loadUnaligned(as: UInt64.self)) }
        let rawType = UInt16(truncatingIfNeeded: header >> 48)
        let flags = UInt16(truncatingIfNeeded: header >> 32)
        let length = Int(UInt32(truncatingIfNeeded: header))

        let limit = channel.map(LinkLimit.open) ?? LinkLimit.beforeWelcome
        guard length <= limit else {
            throw .payloadTooLarge(type: rawType, length: length, limit: limit)
        }
        guard let type = LinkMessageType(rawValue: rawType) else {
            if flags & Self.optionalFlag != 0 { return .skipping(length) }
            throw .unknownType(rawType)
        }
        guard type.sender == sender else { throw .wrongSide(type, expected: sender) }
        guard type.channel == nil || type.channel == channel else {
            throw .wrongChannel(type, open: channel)
        }
        return .payload(type, length: length)
    }
}
