import Testing
@testable import MirrorDeskCLI

struct ScrollShiftTests {
    /// Rows of a long list with a header that stays.
    private func picture(at top: Int) -> [Float] {
        // Lines of 7 rows, their brightness from a fixed random generator.
        var state: UInt64 = 42
        let lines = (0..<600).map { _ in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(state >> 56)
        }
        let list = (0..<4000).map { lines[$0 / 7] }
        return Array(repeating: 40, count: 100) + list[top..<(top + 900)]
    }

    @Test("Finds how far a list moved", arguments: [0, 1, 137, 600])
    func moved(by shift: Int) {
        #expect(ScrollShift.pixels(from: picture(at: 300), to: picture(at: 300 + shift), header: 100, footer: 0, most: 650) == shift)
    }

    @Test("Another page is no movement")
    func other() {
        #expect(ScrollShift.pixels(from: picture(at: 0), to: picture(at: 2500), header: 100, footer: 0, most: 650) == nil)
    }
}
