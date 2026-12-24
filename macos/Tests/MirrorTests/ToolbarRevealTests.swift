import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// When the toolbar shows and hides, with a clock that only the test moves.
@MainActor
@Suite("Toolbar: when it shows", .timeLimit(.minutes(1)))
struct ToolbarRevealTests {
    private let clock = LinkTestClock()
    private let reveal: ToolbarReveal
    private let changes = LinkBox<[Bool]>([])

    init() {
        reveal = ToolbarReveal(clock: clock)
        reveal.onChange = { [changes] shown in changes.edit { $0.append(shown) } }
    }

    /// The hiding task is asleep.
    private func waits() async -> Bool { await mainEventually { clock.waits.count == 1 } }

    /// Lets a task that woke up run on the main actor.
    private func settle() async { for _ in 0..<20 { await Task.yield() } }

    @Test("It shows at once and hides 600 ms after the pointer left, not earlier")
    func delay() async {
        #expect(!reveal.isShown)
        reveal.set(.pointer, true)
        #expect(reveal.isShown && clock.waits.isEmpty)
        reveal.set(.pointer, false)
        #expect(await waits())
        clock.advance(.milliseconds(599))
        await settle()
        #expect(reveal.isShown)
        clock.advance(.milliseconds(1))
        #expect(await mainEventually { !reveal.isShown })
        #expect(changes.value == [true, false] && clock.waits.isEmpty)
    }

    @Test("A pointer that comes back within the delay keeps it, and the delay starts again")
    func comesBack() async {
        reveal.set(.pointer, true)
        reveal.set(.pointer, false)
        #expect(await waits())
        clock.advance(.milliseconds(500))
        reveal.set(.pointer, true)
        #expect(await mainEventually { clock.waits.isEmpty })
        clock.advance(.seconds(5))
        await settle()
        #expect(reveal.isShown)
        reveal.set(.pointer, false)
        #expect(await waits())
        clock.advance(.milliseconds(599))
        await settle()
        #expect(reveal.isShown && changes.value == [true])
    }

    @Test("It stays while any reason is left: pointer, keyboard or a notice")
    func reasons() async {
        reveal.set(.keyboard, true)
        reveal.set(.pointer, true)
        reveal.set(.pointer, false)
        reveal.set(.notice, true)
        reveal.set(.keyboard, false)
        await settle()
        #expect(reveal.isShown && clock.waits.isEmpty)
        reveal.set(.notice, false)
        #expect(await waits())
        clock.advance(.milliseconds(600))
        #expect(await mainEventually { !reveal.isShown })
    }

    @Test("A reason that goes without having come starts nothing, and hiding now leaves no timer")
    func nothing() async {
        reveal.set(.pointer, false)
        reveal.hideNow()
        await settle()
        #expect(clock.waits.isEmpty && changes.value.isEmpty)
        reveal.set(.pointer, true)
        reveal.set(.pointer, false)
        #expect(await waits())
        reveal.hideNow()
        #expect(!reveal.isShown)
        #expect(await mainEventually { clock.waits.isEmpty })
        #expect(changes.value == [true, false])
    }
}
