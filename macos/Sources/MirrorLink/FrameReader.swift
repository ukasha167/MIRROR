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
                guard fill(to: Self.headerSize, from: &chunk) else { return nil }
                state = try parseHeader()
                buffer = Data()
                if case .payload(_, let length) = state { buffer.reserveCapacity(length) }
            case .payload(let type, let length):
                guard fill(to: length, from: &chunk) else { return nil }
                var reader = PayloadReader(buffer, type: type)
                buffer = Data()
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

    /// Moves bytes from the chunk to the buffer. True when the buffer holds `size` bytes.
    private mutating func fill(to size: Int, from chunk: inout Data) -> Bool {
        let part = chunk.prefix(size - buffer.count)
        buffer.append(part)
        // A slice, so the rest of the chunk is not copied for each message in it.
        chunk = chunk.dropFirst(part.count)
        return buffer.count == size
    }

    private func parseHeader() throws(LinkError) -> State {
        let header = buffer.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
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
