import Foundation

/// A message that can be read from a payload and written to a frame. The generated types conform.
public protocol LinkPayload: Sendable, Equatable {
    static var type: LinkMessageType { get }
    init(from reader: inout PayloadReader) throws(LinkError)
    func write(to writer: inout PayloadWriter) throws(LinkError)
}

extension LinkPayload {
    /// The whole frame, header included, ready to send.
    public func frame() throws(LinkError) -> Data {
        var writer = PayloadWriter(Self.type)
        try write(to: &writer)
        return writer.finish()
    }
}

extension LinkMessage {
    public func frame() throws(LinkError) -> Data {
        try payload.frame()
    }
}

extension LinkMessageType {
    /// The largest payload this side may write. `Hello`, `Welcome` and `Failure` have to fit the
    /// limit that applies before `Welcome`.
    var writeLimit: Int {
        channel.map(LinkLimit.open) ?? LinkLimit.beforeWelcome
    }
}
