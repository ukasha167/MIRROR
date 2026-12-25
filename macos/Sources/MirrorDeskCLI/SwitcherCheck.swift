import CoreGraphics
import Foundation
import ImageIO
import MirrorDesk
import MirrorLink
import MirrorRenderer
import UniformTypeIdentifiers

/// The App Switcher on a real phone that stays locked, in the window the app uses. Its window stays off
/// the screen. Starts its own Calculator and Clock, and touches no other task. Needs the cable. Takes about 30 s.
///
/// The pictures in `folder` show the phone. Do not share them.
@MainActor
struct SwitcherCheck {
    private static let calculator = "com.google.android.calculator/com.android.calculator2.Calculator"
    private static let clock = "com.google.android.deskclock/com.android.deskclock.DeskClock"

    /// Samples that 8 digits change at least. The blinking cursor changes fewer.
    private static let digits = 120

    let adb: AdbClient
    let server: ScrcpyServer
    let folder: URL?

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server)
        let tasks = OwnTasks(adb: adb, serial: temporary.phone.serial)
        let window = MirrorWindowController(
            phone: temporary.phone, adbPath: adb.adbPath, serverPath: server.path, mode: .defaultDesk,
            session: LinkWindowSession(link: temporary.link))
        window.onStatus = { print("note: \($0)") }
        do {
            try await run(window, tasks, temporary)
        } catch {
            await tasks.endAll()
            window.close()
            try? await Task.sleep(for: .seconds(2))
            try? await temporary.remove()
            throw error
        }
        await tasks.endAll()
        guard try await tasks.left().isEmpty else { throw CheckFailure("an app that this check started still runs") }
        try await temporary.remove()
        try await Task.sleep(for: .seconds(1))
        let left = try await PhoneTraces(adb: adb, serial: temporary.phone.serial).leftovers()
        guard left.isEmpty else { throw CheckFailure("left behind: \(left.joined(separator: ", "))") }
        print("PASS: the switcher shows, switches and ends the apps of its own display, and nothing is left behind")
    }

    private func run(_ window: MirrorWindowController, _ tasks: OwnTasks, _ temporary: TemporaryLink) async throws {
        window.startHidden()
        try await wait("the window is live") { window.isLive && window.shownDisplay != nil }
        guard let display = window.shownDisplay else { throw CheckFailure("the phone named no display") }
        try await tasks.expect(HomeCheck.home, on: display, "at the start")
        let calculator = try await tasks.start(Self.calculator, on: display)
        let clock = try await tasks.start(Self.clock, on: display)
        print("ok: Calculator and Clock run over Mirror Home")

        let first = try await openSwitcher(window, "first")
        try check(first, [clock, calculator])
        guard window.selectedTask == calculator else { throw CheckFailure("Return would not go to the app before this one") }
        window.chooseCard(task: calculator)
        try await tasks.expect("com.google.android.calculator/", on: display, "after its card")
        print("ok: a card brings its app to the front")

        // Something new to see. A key goes to the app that had the display before for a moment.
        try await Task.sleep(for: .seconds(1))
        try await tasks.expect("com.google.android.calculator/", on: display, "before typing")
        window.type("88888888")
        try await Task.sleep(for: .seconds(1))
        window.pressHome()
        try await tasks.expect(HomeCheck.home, on: display, "after Home")
        let second = try await openSwitcher(window, "after-home")
        try check(second, [calculator, clock])
        guard window.selectedTask == calculator else { throw CheckFailure("after Home, Return would not go to the last app") }
        guard let old = first.first(where: { $0.task == calculator })?.picture, let new = second.first?.picture,
              difference(old, new) > Self.digits else { throw CheckFailure("Calculator's picture does not show what was typed") }
        print("ok: Home keeps the app running, with a new picture")

        try await refusesForeign(temporary, tasks, display, [calculator, clock])
        window.endCard(task: clock)
        for _ in 0..<40 where try await tasks.left().contains(clock) { try await Task.sleep(for: .milliseconds(50)) }
        guard try await tasks.left() == [calculator] else { throw CheckFailure("the button did not end Clock alone") }
        print("ok: the button ends its app and no other")

        window.close()
        for _ in 0..<60 where try await tasks.display(of: calculator) != 0 { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .seconds(1))
        guard try await tasks.display(of: calculator) == 0 else { throw CheckFailure("the app ended with its window") }
        guard try await !tasks.isFirst(calculator, on: 0) else { throw CheckFailure("the app is in front on the phone") }
        print("ok: after the window closed the app runs in the background of the phone")
    }

    /// Another session of the same Mac may not touch these apps, which are not on its display.
    private func refusesForeign(_ temporary: TemporaryLink, _ tasks: OwnTasks, _ display: Int, _ foreign: [Int]) async throws {
        let other = LinkWindowSession(link: temporary.link)
        let answers = AnswerLog()
        other.onEvent = { answers.add($0) }
        defer { other.stop() }
        let config = NativeMirrorConfig(mode: .defaultDesk, serverPath: server.path, transport: .usb)
        try await other.start(config, on: temporary.phone, app: nil)
        for (index, task) in foreign.compactMap({ UInt32(exactly: $0) }).enumerated() {
            let number = UInt32(index * 3)
            other.ask(.picture(GetTaskPicture(request: number + 1, task: task)))
            other.ask(.command(TaskCommand(request: number + 2, task: task, action: .bringToFront)))
            other.ask(.command(TaskCommand(request: number + 3, task: task, action: .end)))
        }
        try await wait("6 answers to requests for foreign tasks") { answers.count == 6 }
        guard answers.areAllRefused else { throw CheckFailure("a session reached an app on another display") }
        guard try await Set(tasks.left()) == Set(foreign) else { throw CheckFailure("a refused request ended an app") }
        try await tasks.expect(HomeCheck.home, on: display, "after the refused requests")
        print("ok: another session gets no picture of these apps, and can neither move nor end them")
    }

    private func openSwitcher(_ window: MirrorWindowController, _ name: String) async throws -> [MirrorWindowController.SeenCard] {
        let start = ContinuousClock.now
        func ms() -> Int { Int((.now - start) / .milliseconds(1)) }
        window.pressRecents()
        try await wait("the list") { window.seenCards != nil }
        let list = ms()
        try await wait("the first picture") { window.seenCards?.contains { $0.picture != nil } ?? false }
        let first = ms()
        try await wait("all pictures") { window.seenCards?.allSatisfy { !$0.isWaiting } ?? false }
        print("ok: switcher opened: cards after \(list) ms, first picture after \(first) ms, all after \(ms()) ms")
        for isDark in [false, true] {
            if let image = window.drawSwitcher(isDark: isDark) { try save(image, "switcher-\(name)-\(isDark ? "dark" : "light")") }
        }
        return window.seenCards ?? []
    }

    /// `expected` are the apps, front first. The phone's own apps come after them, and are not looked at.
    /// Mirror Home must not be one of them.
    private func check(_ all: [MirrorWindowController.SeenCard], _ expected: [Int]) throws {
        let cards = all.prefix(expected.count)
        guard !all.contains(where: { $0.package == "dev.mirror.companion" }) else { throw CheckFailure("Mirror Home has a card") }
        guard cards.map(\.task) == expected else { throw CheckFailure("\(cards.count) cards, or in another order. Expected \(expected.count)") }
        for card in cards {
            guard let picture = card.picture else { throw CheckFailure("\(card.name) has no picture") }
            let colours = colours(picture)
            guard colours > 8 else { throw CheckFailure("the picture of \(card.name) has only \(colours) colours") }
            guard card.hasIcon, card.name != card.package else { throw CheckFailure("\(card.package) has no icon or no name") }
            print("ok: \(card.name), \(picture.width) x \(picture.height), \(colours) colours")
        }
    }

    private func wait(_ what: String, _ condition: () -> Bool) async throws {
        for _ in 0..<2500 where !condition() { try await Task.sleep(for: .milliseconds(2)) }
        if !condition() { throw CheckFailure("waited 5 s for \(what)") }
    }

    private func pixels(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 100 * 100 * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 400,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: 100, height: 100))
        }
        return bytes
    }

    /// Steps of 16, so that the noise of JPEG does not count.
    private func colours(_ image: CGImage) -> Int {
        let bytes = pixels(image)
        return Set(stride(from: 0, to: bytes.count, by: 4).map { [bytes[$0] / 16, bytes[$0 + 1] / 16, bytes[$0 + 2] / 16] }).count
    }

    /// Samples that differ clearly.
    private func difference(_ one: CGImage, _ other: CGImage) -> Int {
        zip(pixels(one), pixels(other)).count { abs(Int($0) - Int($1)) > 40 }
    }

    private func save(_ image: CGImage, _ name: String) throws {
        guard let folder else { return }
        let file = folder.appendingPathComponent("\(name).png")
        guard let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CheckFailure("cannot write \(file.path)")
        }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw CheckFailure("cannot write \(file.path)") }
    }
}

private final class AnswerLog: @unchecked Sendable {
    private let lock = NSLock()
    private var results: [LinkSession.TaskAnswer] = []

    func add(_ event: WindowSessionEvent) {
        if case .task(let answer) = event { lock.withLock { results.append(answer) } }
    }

    var count: Int { lock.withLock { results.count } }
    var areAllRefused: Bool {
        lock.withLock { results.allSatisfy { if case .result(let result) = $0 { result.outcome == .notOnDisplay } else { false } } }
    }
}
