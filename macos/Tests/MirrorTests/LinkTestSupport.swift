import Foundation
@testable import MirrorLink

/// The frames in protocol/golden.txt, which the Java tests read too. Python writes them, so they do
/// not depend on the codec under test.
enum Golden {
    static let frames: [LinkMessageType: Data] = {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // MirrorTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // macos
            .deletingLastPathComponent()
            .appendingPathComponent("protocol/golden.txt")
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        var frames: [LinkMessageType: Data] = [:]
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let frame = Data(hex: line.split(separator: " ").last ?? "")
            let type = frame.prefix(2).reduce(UInt16(0)) { $0 << 8 | UInt16($1) }
            if let type = LinkMessageType(rawValue: type) { frames[type] = frame }
        }
        return frames
    }()

    static func frame(_ type: LinkMessageType) -> Data {
        frames[type] ?? Data()
    }

    static func payload(_ type: LinkMessageType) -> Data {
        Data(frame(type).dropFirst(8))
    }

    /// The golden payload with zeros after it, up to `size` bytes, as a newer minor version may send.
    static func padded(_ type: LinkMessageType, to size: Int) -> Data {
        let payload = payload(type)
        return rawFrame(type.rawValue, payload: payload + Data(count: size - payload.count))
    }
}

extension Data {
    init(hex: some StringProtocol) {
        let digits = hex.compactMap(\.hexDigitValue)
        self.init(stride(from: 0, to: digits.count - 1, by: 2).map { UInt8(digits[$0] << 4 | digits[$0 + 1]) })
    }

    init(bigEndian value: some FixedWidthInteger) {
        self = Swift.withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }
}

func rawFrame(_ type: UInt16, flags: UInt16 = 0, length: UInt32? = nil, payload: Data = Data()) -> Data {
    Data(bigEndian: type) + Data(bigEndian: flags) + Data(bigEndian: length ?? UInt32(payload.count)) + payload
}

extension FrameReader {
    /// A reader in the state in which this type is allowed.
    init(for type: LinkMessageType) {
        self.init(from: type.sender)
        if let channel = type.channel { open(channel) }
    }

    mutating func all(in chunk: Data) throws(LinkError) -> [LinkMessage] {
        var chunk = chunk
        var messages: [LinkMessage] = []
        while let message = try next(from: &chunk) { messages.append(message) }
        return messages
    }
}

/// Reads the only message in `frame`.
func readOne(_ type: LinkMessageType, _ frame: Data? = nil) throws(LinkError) -> LinkMessage? {
    var reader = FrameReader(for: type)
    let messages = try reader.all(in: frame ?? Golden.frame(type))
    return messages.count == 1 ? messages.first : nil
}
