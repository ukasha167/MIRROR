import Testing
import Foundation
@testable import MirrorRenderer

@Suite("scrcpy stream and control wire formats")
struct RendererWireTests {
    @Test("ScrcpyV4StreamDemuxer parses handshake, session resize, config, and keyframes")
    func testScrcpyV4Demuxer() throws {
        var stream = Data()
        stream.append(0x00) // dummy byte

        // 64B device name
        var nameBytes = Data("Galaxy S23 Ultra".utf8)
        nameBytes.append(Data(repeating: 0, count: 64 - nameBytes.count))
        stream.append(nameBytes)

        // 4B codec ID: "h265"
        stream.append(Data("h265".utf8))

        // Session resize packet (Bit 63 set, width=1080, height=2340)
        stream.append(contentsOf: [0x80, 0x00, 0x00, 0x01])
        stream.append(contentsOf: [0x00, 0x00, 0x04, 0x38]) // 1080
        stream.append(contentsOf: [0x00, 0x00, 0x09, 0x24]) // 2340

        // Config frame (Bit 62 set, size=4)
        stream.append(contentsOf: [0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
        stream.append(contentsOf: [0x00, 0x00, 0x00, 0x04])
        stream.append(contentsOf: [0x00, 0x00, 0x00, 0x01])

        // Keyframe (Bit 61 set, pts=1234, size=3)
        stream.append(contentsOf: [0x20, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 0xD2])
        stream.append(contentsOf: [0x00, 0x00, 0x00, 0x03])
        stream.append(contentsOf: [0xAA, 0xBB, 0xCC])

        let demuxer = ScrcpyV4StreamDemuxer(expectDummyByte: true)
        let events = try demuxer.feed(data: stream)

        #expect(events.count == 4)
        #expect(events[0] == .deviceHandshake(deviceName: "Galaxy S23 Ultra", codec: .h265))
        #expect(events[1] == .sessionResize(width: 1080, height: 2340, isClientResized: true))
        guard case .frame(let cfg) = events[2] else {
            Issue.record("Expected config packet")
            return
        }
        #expect(cfg.isConfig == true)
        guard case .frame(let key) = events[3] else {
            Issue.record("Expected keyframe packet")
            return
        }
        #expect(key.isKeyframe == true)
        #expect(key.ptsMicroseconds == 1234)
        #expect(key.payload == Data([0xAA, 0xBB, 0xCC]))
    }

    @Test("NALParser converts Annex B HEVC stream to 4-byte length-prefixed slices")
    func testAnnexBToLengthPrefixed() {
        let parser = NALParser()
        var annexB = Data()
        annexB.append(contentsOf: [0x00, 0x00, 0x00, 0x01, 0x40, 0x01, 0x0C]) // HEVC VPS (32)
        annexB.append(contentsOf: [0x00, 0x00, 0x00, 0x01, 0x42, 0x01, 0x01]) // HEVC SPS (33)
        annexB.append(contentsOf: [0x00, 0x00, 0x01, 0x44, 0x01, 0xC0])       // HEVC PPS (34)
        annexB.append(contentsOf: [0x00, 0x00, 0x00, 0x01, 0x26, 0x01, 0xAF, 0x55]) // HEVC IDR (19)

        let params = parser.extractHEVCParameterSets(from: annexB)
        #expect(params?.vps == Data([0x40, 0x01, 0x0C]))
        #expect(params?.sps == Data([0x42, 0x01, 0x01]))
        #expect(params?.pps == Data([0x44, 0x01, 0xC0]))

        let sliceOnly = parser.convertAnnexBToLengthPrefixed(annexB, codec: .h265, includeParameterSets: false)
        // Expected: [00, 00, 00, 04, 0x26, 0x01, 0xAF, 0x55]
        #expect(sliceOnly == Data([0x00, 0x00, 0x00, 0x04, 0x26, 0x01, 0xAF, 0x55]))
    }

    @Test("ScrcpyControlEncoder produces exact big-endian binary control frames")
    func testControlEncoderWireLayouts() {
        let touch = ScrcpyControlEncoder.injectTouch(
            action: .down, x: 540, y: 1200, screenWidth: 1080, screenHeight: 2400, pressure: 1.0
        )
        #expect(touch.count == 32)
        #expect(touch[0] == 2)
        #expect(touch[1] == 0)
        #expect(Array(touch[2..<10]) == Array(repeating: 0xFF, count: 8)) // pointerId = -1
        #expect(Array(touch[22..<24]) == [0xFF, 0xFF]) // pressure 1.0

        let scroll = ScrcpyControlEncoder.injectScroll(
            x: 100, y: 200, screenWidth: 1080, screenHeight: 2400, horizontalScroll: 0, verticalScroll: -16.0
        )
        #expect(scroll.count == 21)
        #expect(scroll[0] == 3)
        #expect(Array(scroll[15..<17]) == [0x80, 0x00]) // -16 -> -32768 BE

        let startApp = ScrcpyControlEncoder.startApp(packageName: "com.whatsapp")
        #expect(startApp[0] == 16)
        #expect(startApp[1] == 12) // 1-byte length prefix per scrcpy 4.1
        #expect(String(data: startApp.dropFirst(2), encoding: .utf8) == "com.whatsapp")
    }
}
