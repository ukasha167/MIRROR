import Foundation
import MirrorDesk
import MirrorLink
import MirrorRenderer

/// `mirror-desk type-check moves`: types without a pause while the session goes from USB to Wi-Fi and back, and
/// compares the field with what was sent. Once through Mirror Keyboard, and once as scrcpy messages, the way of touches.
extension TypeCheck {
    /// The phone reports at most 1000 characters before the caret.
    private static let mostKeys = 900
    /// Fewer than this during both moves together would show nothing.
    private static let leastKeys = 10

    private enum Way: String, CaseIterable {
        case keyboard = "Mirror Keyboard", control = "scrcpy messages"
    }

    func moves(_ session: LinkSession, _ link: PhoneLink, _ typist: inout Typist, _ news: FieldNews, _ front: FrontApp, _ display: Int) async throws {
        for way in Way.allCases {
            try await front.require(Self.search, on: display)
            let keys = KeyCount()
            let first = typist
            let typing = Task { () -> (String, Typist) in
                var (typist, sent) = (first, "")
                while !keys.isDone, sent.count < Self.mostKeys {
                    let key = Self.key(sent.count)
                    switch way {
                    case .keyboard: try await typist.insert(key)
                    case .control: try await session.sendControl(ScrcpyControlEncoder.injectText(key))
                    }
                    sent += key
                    keys.add()
                    try await Task.sleep(for: Self.keyPause)
                }
                return (sent, typist)
            }
            var during = 0
            do {
                for (kind, name) in [(LinkPath.Kind.lastAddress, "USB to Wi-Fi"), (.usb, "Wi-Fi to USB")] {
                    try await Task.sleep(for: .milliseconds(500))
                    let (before, start) = (keys.count, ContinuousClock.now)
                    try await link.moveSessions(to: kind)
                    guard await session.path?.kind == kind else { throw CheckFailure("\(name): the session is not on \(kind)") }
                    during += keys.count - before
                    print("\(way.rawValue), \(name): \(keys.count - before) keys during a move of \(Int((ContinuousClock.now - start) / .milliseconds(1))) ms")
                }
                try await Task.sleep(for: .milliseconds(500))
            } catch {
                keys.finish()
                _ = try? await typing.value
                throw error
            }
            keys.finish()
            let sent: String
            (sent, typist) = try await typing.value
            guard sent.count < Self.mostKeys else { throw CheckFailure("\(way.rawValue): the moves took too long, so the field no longer shows every key") }
            guard during >= Self.leastKeys else { throw CheckFailure("\(way.rawValue): only \(during) keys fell into the moves. Expected \(Self.leastKeys)") }
            do {
                _ = try await news.wait("the text") { $0.field.flatMap { $0.text == sent ? $0 : nil } }
            } catch {
                throw CheckFailure("\(way.rawValue): \(Self.difference(sent, news.text))")
            }
            print("ok: \(way.rawValue): all \(sent.count) keys arrived once and in order")
            try await front.require(Self.search, on: display)
            try await typist.press(Self.letterA, Self.control)
            try await typist.press(Self.backspace)
            _ = try await news.wait("an empty field") { $0.field.flatMap { $0.text.isEmpty ? $0 : nil } }
        }
    }

    /// Letters and digits in a row of 35, so that a lost, doubled or swapped key shows.
    static func key(_ index: Int) -> String {
        let keys = Array("abcdefghijklmnopqrstuvwxyz123456789")
        return String(keys[index % keys.count])
    }

    /// Where the two begin to differ, for the error.
    static func difference(_ sent: String, _ got: String) -> String {
        let same = zip(sent, got).prefix { $0 == $1 }.count
        let (wanted, found) = (sent.dropFirst(same).prefix(12), got.dropFirst(same).prefix(12))
        return "sent \(sent.count) keys, \(got.count) arrived. From key \(same + 1) on: expected \"\(wanted)\", got \"\(found)\""
    }
}

/// How many keys have gone out, and whether to stop.
private final class KeyCount: @unchecked Sendable {
    private let lock = NSLock()
    private var keys = 0, done = false

    var count: Int { lock.withLock { keys } }
    var isDone: Bool { lock.withLock { done } }
    func add() { lock.withLock { keys += 1 } }
    func finish() { lock.withLock { done = true } }
}
