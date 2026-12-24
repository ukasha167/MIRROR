import Testing
import Foundation
@testable import MirrorRenderer

@Suite("scrcpy control wire format")
struct RendererWireTests {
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
