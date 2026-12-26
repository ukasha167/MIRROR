import Foundation
import MirrorLink
import MirrorRenderer

extension TypeCheck {
    private static let word = "mirror"
    private static let size: (width: UInt16, height: UInt16) = (1080, 2340)

    /// A long press selects the word under the finger. It does so after Android's long press time, and a hard press
    /// (force click, right-click) sooner. A pointer hovers before each, as it does before every click on the Mac.
    func presses(_ session: LinkSession, _ typist: inout Typist, _ news: FieldNews, _ front: FrontApp, _ display: Int) async throws {
        var took: [Bool: Duration] = [:]
        for isHard in [false, true] {
            try await typist.press(Self.letterA, Self.control)
            try await typist.press(Self.backspace)
            try await typist.insert(Self.word)
            let last = typist.sequence
            _ = try await news.wait("a word to press on") { $0.field.flatMap { $0.sequence == last && $0.text == Self.word ? $0 : nil } }
            // The caret slides to its place.
            try await Task.sleep(for: .milliseconds(500))
            let caret = try await news.wait("the caret") { $0.caret }
            guard caret.x > 40 else { throw CheckFailure("the caret is at \(caret.x), so the word is not to its left") }
            let (x, y) = (Int32(caret.x) - 30, (Int32(caret.top) + Int32(caret.bottom)) / 2)
            func send(_ action: ScrcpyControlEncoder.TouchAction, buttons: UInt32 = 0) async throws {
                try await session.sendControl(ScrcpyControlEncoder.injectTouch(
                    action: action, pointerId: ScrcpyControlEncoder.fingerPointerId, x: x, y: y, screenWidth: Self.size.width,
                    screenHeight: Self.size.height, pressure: action == .up ? 0 : 1, actionButton: 0, buttons: buttons))
            }
            try await front.require(Self.search, on: display)
            for leaves in [false, true] {
                try await session.sendControl(ScrcpyControlEncoder.hover(
                    x: x, y: y, screenWidth: Self.size.width, screenHeight: Self.size.height, leaves: leaves))
            }
            let start = ContinuousClock.now
            try await send(.down)
            if isHard {
                try await Task.sleep(for: .seconds(MirrorSurfaceView.hardPressDelay))
                try await send(.move, buttons: ScrcpyControlEncoder.hardPressMask)
            }
            do {
                _ = try await news.wait("a \(isHard ? "hard" : "long") press to select the word") {
                    $0.field.flatMap { $0.selectionStart == 0 && $0.selectionEnd == UInt16(Self.word.count) ? $0 : nil }
                }
            } catch {
                try? await send(.up)
                throw error
            }
            took[isHard] = ContinuousClock.now - start
            try await Task.sleep(for: .milliseconds(300))
            try await send(.up)
        }
        guard let long = took[false], let hard = took[true] else { return }
        print("a long press selected the word after \(long), a hard press after \(hard)")
        guard hard < long - .milliseconds(100) else { throw CheckFailure("a hard press is no faster than a long one. Is scrcpy-server current?") }
    }
}
