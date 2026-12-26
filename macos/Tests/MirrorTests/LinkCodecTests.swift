import Foundation
import Testing
@testable import MirrorLink

@Suite("Link message codec")
struct LinkCodecTests {
    @Test("Every message has a golden frame and encodes back to the same bytes", arguments: LinkMessageType.allCases)
    func goldenRoundTrip(type: LinkMessageType) throws {
        let frame = try #require(Golden.frames[type])
        let message = try #require(try readOne(type, frame))
        #expect(Swift.type(of: message.payload).type == type)
        #expect(try message.frame() == frame)
        #expect(try readOne(type, message.frame()) == message)
    }

    /// Written by hand, so an error that reading and writing share cannot hide.
    @Test("Golden frames decode to the right values")
    func goldenValues() throws {
        let text = "Pixel \u{e9} \u{1f4f1}"
        #expect(try readOne(.hello) == .hello(Hello(
            major: 0x81, minor: 0x82, channel: .files, session: try id("83848586-8788-898A-8B8C-8D8E8F909192"),
            build: text)))
        #expect(try readOne(.openSession) == .openSession(OpenSession(
            session: try id("81828384-8586-8788-898A-8B8C8D8E8F90"), width: 0x9192, height: 0x9394, dpi: 0x9596,
            maxFps: 0x97, systemBars: true, videoCodec: .h265, bitRate: 0x9899_9a9b, audioCodec: .opus,
            startApp: text)))
        #expect(try readOne(.videoFrame) == .videoFrame(VideoFrame(
            timeUs: 0x8182_8384_8586_8788, keyFrame: true, data: Data([0x89, 0x8a, 0x8b, 0x8c, 0x8d]))))
    }

    private func id(_ text: String) throws -> UUID {
        try #require(UUID(uuidString: text))
    }

    @Test("A payload cut at any byte is too short", arguments: LinkMessageType.allCases)
    func shortPayload(type: LinkMessageType) {
        let payload = Golden.payload(type)
        for size in 0..<payload.count {
            let error = #expect(throws: LinkError.self) {
                try readOne(type, rawFrame(type.rawValue, payload: payload.prefix(size)))
            }
            guard case .payloadTooShort(type, _, let expected, let actual) = error else {
                Issue.record("\(size) bytes of \(type) gave \(String(describing: error))")
                continue
            }
            #expect(actual < expected)
        }
    }

    @Test("Fields that a newer minor version added are ignored", arguments: LinkMessageType.allCases)
    func longerPayload(type: LinkMessageType) throws {
        let longer = Golden.padded(type, to: Golden.payload(type).count + 7)
        #expect(try readOne(type, longer) == readOne(type))
    }

    @Test("A field that claims 4 GiB is compared with what is left")
    func falseFieldLength() {
        #expect(throws: LinkError.payloadTooShort(
            .scrcpyControl, field: "message", expected: 0xffff_ffff, actual: 1)) {
            try readOne(.scrcpyControl, rawFrame(23, payload: Data(hex: "ffffffff00")))
        }
    }

    @Test("A bool other than 0 or 1 is an error")
    func badBool() throws {
        #expect(try readOne(.setVideoPaused, rawFrame(22, payload: Data([0]))) == .setVideoPaused(.init(paused: false)))
        #expect(throws: LinkError.badBool(.setVideoPaused, field: "paused", value: 2)) {
            try readOne(.setVideoPaused, rawFrame(22, payload: Data([2])))
        }
    }

    @Test("An unknown enum value is an error")
    func unknownValue() {
        #expect(throws: LinkError.unknownValue(.failure, field: "code", enumeration: "ErrorCode", value: 200)) {
            try readOne(.failure, rawFrame(3, payload: Data([200, 0, 0])))
        }
    }

    @Test("Text that is not UTF-8 is an error", arguments: [
        "ff", // never occurs
        "c0af", // "/" in two bytes
        "eda080", // half of a surrogate pair
        "f09f93", // cut-off character
    ])
    func invalidUTF8(text: String) {
        let bytes = Data(hex: text)
        let payload = Data([1]) + Data(bigEndian: UInt16(bytes.count)) + bytes
        #expect(throws: LinkError.invalidUTF8(.failure, field: "detail")) {
            try readOne(.failure, rawFrame(3, payload: payload))
        }
    }

    @Test("A message over its limit is not written")
    func writeLimits() throws {
        let limit = LinkLimit.open(.control)
        #expect(try ScrcpyControl(message: Data(count: limit - 4)).frame().count == limit + 8)
        #expect(throws: LinkError.payloadTooLarge(type: 23, length: limit + 1, limit: limit)) {
            try ScrcpyControl(message: Data(count: limit - 3)).frame()
        }
        // Failure: 1 byte of code, 2 bytes of length, then the text.
        #expect(try Failure(code: .displayFailed, detail: String(repeating: "x", count: 4093)).frame().count == 4104)
        #expect(throws: LinkError.payloadTooLarge(type: 3, length: 4097, limit: 4096)) {
            try Failure(code: .displayFailed, detail: String(repeating: "x", count: 4094)).frame()
        }
    }

    @Test("A string longer than its u16 length is not written")
    func stringTooLong() throws {
        _ = try open(app: 65535).frame()
        #expect(throws: LinkError.stringTooLong(.openSession, field: "startApp", length: 65536, limit: 65535)) {
            try open(app: 65536).frame()
        }
    }

    private func open(app count: Int) -> OpenSession {
        OpenSession(session: UUID(), width: 1, height: 1, dpi: 1, maxFps: 60, systemBars: false, videoCodec: .h264,
                    bitRate: 1, audioCodec: .none, startApp: String(repeating: "x", count: count))
    }
}
