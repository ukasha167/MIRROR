import Foundation
import MirrorDesk
import MirrorLink

/// Runs the new link on a real phone, the way a window uses it: pair over the cable, open an app,
/// press a key, lose the connection, move between USB and Wi-Fi, and leave the phone as it was.
/// Needs the cable, and Wi-Fi on the same network. Takes about 40 s. Opens no window.
struct LinkCheck {
    let adb: AdbClient
    let server: ScrcpyServer

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server) {
            try await OwnTasks(adb: adb, serial: $0).requireClosed(Calculator.package)
        }
        let tasks = await OwnTasks(adb: adb, serial: temporary.phone.serial)
        let traces = PhoneTraces(adb: adb, serial: temporary.phone.serial)
        let session = LinkWindowSession(link: temporary.link)
        do {
            print("ok: paired over USB, the helper answers")
            try await run(temporary, session, tasks)
        } catch {
            await tasks.endAll()
            session.stop()
            try? await temporary.remove()
            throw error
        }
        await tasks.endAll()
        session.stop()
        // The phone closes the display. `remove` would end it too, and hide a session that stays.
        try await Task.sleep(for: .seconds(2))
        let servers = try await traces.sessionServers()
        guard servers == 0 else { throw CheckFailure("\(servers) scrcpy servers run after the session closed") }
        try await temporary.remove()
        try await Task.sleep(for: .seconds(1))
        let left = try await traces.leftovers()
        guard left.isEmpty else { throw CheckFailure("left behind: \(left.joined(separator: ", "))") }
        print("PASS: the link works on USB and Wi-Fi, and nothing is left on the phone or in adb")
    }

    private func run(_ temporary: TemporaryLink, _ session: LinkWindowSession, _ tasks: OwnTasks) async throws {
        let (link, phone) = (temporary.link, temporary.phone)
        let events = EventLog()
        session.onEvent = { events.add($0) }
        let calculator = Calculator(session: session, adb: adb, serial: phone.serial, tasks: tasks)
        try await calculator.open(on: phone, serverPath: server.path)
        guard let display = events.displays.last else { throw CheckFailure("the phone named no display") }
        print("ok: Calculator on display \(display), \(calculator.watch.times.count) frames decoded")

        try await press(calculator, "on USB")

        let before = calculator.watch.times.count
        guard let connected = session.session else { throw CheckFailure("the session ended") }
        await connected.dropConnections()
        guard await events.wait(for: [.reconnecting, .live]) else {
            throw CheckFailure("no picture 10 s after the connection was dropped. Events: \(events.all)")
        }
        guard Set(events.displays) == [display] else {
            throw CheckFailure("resumed on another display: \(events.displays), expected only \(display)")
        }
        // The link is live a moment before the first frame is decoded.
        for _ in 0..<100 where calculator.watch.times.count <= before { try await Task.sleep(for: .milliseconds(20)) }
        guard calculator.watch.times.count > before else { throw CheckFailure("no new frame 2 s after the session resumed") }
        print("ok: dropped the connection, resumed on the same display")
        try await press(calculator, "after the resume")

        try await move(link, connected, calculator, display, phone)
        guard Set(events.displays) == [display] else { throw CheckFailure("a move made a new display: \(events.displays)") }
        guard !events.all.suffix(from: events.mark).contains(.reconnecting) else {
            throw CheckFailure("the window would have shown \"Reconnecting\" during a move")
        }
    }

    private func press(_ calculator: Calculator, _ place: String) async throws {
        guard let time = try await calculator.press() else { throw CheckFailure("a touch changed nothing \(place)") }
        print("ok: touch \(place), picture changed after \(Int(time / .milliseconds(1))) ms")
    }

    /// The phone presses the key itself during the moves, so frames keep coming whatever the link does.
    private func move(
        _ link: PhoneLink, _ session: LinkSession, _ calculator: Calculator, _ display: Int, _ phone: PhoneEndpoint
    ) async throws {
        let (x, y) = (1080 * Calculator.key.x / 100, 2340 * Calculator.key.y / 100)
        let loop = FrontApp.loop("input -d \(display) tap \(x) \(y)", while: Calculator.package, on: display)
        // `timeout` ends it on the phone even when this program dies.
        let taps = Task { [adb] in
            try await ProcessCommandRunner().run(adb.adbPath, [
                "-s", phone.serial, "shell", "timeout 15 sh -c '\(loop)'",
            ])
        }
        try await Task.sleep(for: .seconds(1))
        try await part("still on USB", session, .usb, calculator) {}
        try await part("USB to Wi-Fi", session, .lastAddress, calculator) { try await link.moveSessions(to: .lastAddress) }
        try await part("Wi-Fi to USB", session, .usb, calculator) { try await link.moveSessions(to: .usb) }
        guard try await !taps.value.stdout.contains(FrontApp.stopped) else {
            throw CheckFailure("another app came to the front during the moves, so the check stopped touching the screen")
        }
    }

    private func part(
        _ name: String, _ session: LinkSession, _ kind: LinkPath.Kind, _ calculator: Calculator, _ work: () async throws -> Void
    ) async throws {
        let start = ContinuousClock.now
        try await work()
        let took = ContinuousClock.now - start
        try await Task.sleep(for: .seconds(2))
        let end = ContinuousClock.now
        guard await session.path?.kind == kind else { throw CheckFailure("\(name): the session is not on \(kind)") }
        let times = calculator.watch.times.filter { $0 >= start }
        let edges = [start] + times + [end]
        let gap = zip(edges, edges.dropFirst()).map { $1 - $0 }.max() ?? .zero
        guard times.count > 10 else { throw CheckFailure("\(name): only \(times.count) frames in \(end - start)") }
        print("ok: \(name) in \(Int(took / .milliseconds(1))) ms, \(times.count) frames, longest gap \(Int(gap / .milliseconds(1))) ms")
    }
}

/// What the session told its window.
private final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [WindowSessionEvent] = []
    private var resumedAt = 0

    func add(_ event: WindowSessionEvent) {
        if case .note(let text) = event { print("note: \(text)") }
        lock.withLock { events.append(event) }
    }

    var all: [WindowSessionEvent] { lock.withLock { events } }
    /// The number of events when `wait` last succeeded.
    var mark: Int { lock.withLock { resumedAt } }
    var displays: [Int] { all.compactMap { if case .display(let id) = $0 { id } else { nil } } }

    /// Waits up to 10 s until `wanted` came in this order.
    func wait(for wanted: [WindowSessionEvent]) async -> Bool {
        for _ in 0..<200 {
            var rest = wanted[...]
            for event in all where event == rest.first { rest = rest.dropFirst() }
            if rest.isEmpty {
                lock.withLock { resumedAt = events.count }
                return true
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}

/// What the link could leave on the phone and in adb.
struct PhoneTraces {
    let adb: AdbClient
    let serial: String

    private func run(_ arguments: [String]) async throws -> [Substring] {
        try await ProcessCommandRunner().run(adb.adbPath, arguments).stdout.split(whereSeparator: \.isNewline)
    }

    private func processes() async throws -> [Substring] { try await run(["-s", serial, "shell", "ps", "-A", "-o", "ARGS"]) }

    /// Only the helper starts servers with `cleanup=false` and a video display.
    func sessionServers() async throws -> Int {
        try await processes().filter {
            $0.hasPrefix("app_process") && $0.contains("cleanup=false") && $0.contains("new_display=")
        }.count
    }

    func leftovers() async throws -> [String] {
        var left: [String] = []
        if try await sessionServers() > 0 { left.append("a scrcpy server") }
        if try await processes().contains(where: { $0.contains("dev.mirror.helper") }) { left.append("the helper") }
        if try await !run(["-s", serial, "shell", "ls -d /data/local/tmp/mirror-helper 2>/dev/null"]).isEmpty {
            left.append("the helper's folder")
        }
        if try await run(["forward", "--list"]).contains(where: { $0.hasPrefix(serial) && $0.hasSuffix(" tcp:47113") }) {
            left.append("an adb forward")
        }
        return left
    }
}
