import CoreVideo
import Foundation
import MirrorDesk
import MirrorLink
import MirrorRenderer

/// Flings Settings by the same movement in three ways, and measures how far the list goes: a finger on the phone
/// (Android's own `input swipe`), the Mac's touchpad events, and the finger that Mirror sent before link 1.9.
/// The touchpad has to go as far as the finger, within 10%. It opens no window. Replaces the phone's pairing.
struct FlingCheck {
    let adb: AdbClient
    let server: ScrcpyServer
    let wifi: Bool

    private static let app = "com.android.settings"
    private static let rounds = 5
    private static let (width, height) = (1080, 2340)
    /// The movement: 200 pixels up in 176 ms, a step every 8 ms.
    private static let (x, from, distance, steps, stepMs) = (540, 1500, 200, 22, 8)

    private enum Way: String, CaseIterable { case finger = "finger on the phone", touchpad = "touchpad events", drag = "finger from the Mac" }

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server) {
            try await OwnTasks(adb: adb, serial: $0).requireClosed(Self.app)
        }
        let tasks = await OwnTasks(adb: adb, serial: temporary.phone.serial)
        let last = NewestPicture()
        let player = LinkMediaPlayer(onPicture: { picture, _ in last.set(picture) }, onEvent: { _ in })
        var session: LinkSession?
        let went: [Way: [Int]]
        do {
            let opened = try await temporary.link.openSession(request, sink: player)
            session = opened
            if wifi { try await temporary.link.moveSessions(to: .lastAddress) }
            went = try await measure(opened, temporary.phone.serial, tasks, last)
        } catch {
            await end(tasks, session, player)
            try? await temporary.remove()
            throw error
        }
        await end(tasks, session, player)
        try await temporary.remove()
        try report(went)
    }

    private var request: OpenSession {
        OpenSession(session: UUID(), width: UInt16(Self.width), height: UInt16(Self.height), dpi: 420, maxFps: 60, systemBars: false,
                    videoCodec: .h265, bitRate: 16_000_000, audioCodec: .none, startApp: Self.app)
    }

    private func end(_ tasks: OwnTasks, _ session: LinkSession?, _ player: LinkMediaPlayer) async {
        await tasks.endAll()
        await session?.close()
        player.close()
    }

    private func measure(_ session: LinkSession, _ serial: String, _ tasks: OwnTasks, _ last: NewestPicture) async throws -> [Way: [Int]] {
        var display: Int?
        for await event in session.events {
            if case .opened(let opened) = event { display = Int(opened.displayId); break }
        }
        guard let display else { throw CheckFailure("the session ended before it named its display") }
        try await tasks.note(Self.app, on: display)
        try await Task.sleep(for: .seconds(2))
        let front = FrontApp(adb: adb, serial: serial)
        func swipe(_ from: Int, _ to: Int, _ ms: Int) async throws {
            try await front.require(Self.app, on: display)
            _ = try await ProcessCommandRunner().run(
                adb.adbPath, ["-s", serial, "shell", "input -d \(display) swipe \(Self.x) \(from) \(Self.x) \(to) \(ms)"])
        }
        // Over Wi-Fi the pictures may pause while the list still moves.
        let quiet = Duration.milliseconds(wifi ? 1500 : 400)
        var went: [Way: [Int]] = [:]
        for _ in 0..<Self.rounds {
            for way in Way.allCases {
                // Back to the top of the list, so that each fling starts at the same place.
                try await swipe(700, 1900, 120)
                try await last.rest(quiet)
                let before = try ScrollShift.rows(of: last.picture())
                switch way {
                case .finger: try await swipe(Self.from, Self.from - Self.distance, Self.steps * Self.stepMs)
                case .touchpad, .drag:
                    try await front.require(Self.app, on: display)
                    try await move(session, asTouchpad: way == .touchpad)
                }
                try await Task.sleep(for: .milliseconds(300))
                try await last.rest(quiet)
                let after = try ScrollShift.rows(of: last.picture())
                // The status bar and the search field stay where they are.
                guard let shift = ScrollShift.pixels(from: before, to: after, header: 420, footer: 60, most: 1500) else {
                    throw CheckFailure("the pictures before and after a fling do not match, so its length is not known")
                }
                went[way, default: []].append(shift)
            }
        }
        return went
    }

    private func move(_ session: LinkSession, asTouchpad: Bool) async throws {
        let start = ContinuousClock.now
        let step = -CGFloat(Self.distance) / CGFloat(Self.steps)
        func send(_ index: Int, _ action: TouchpadAction, _ finger: ScrcpyControlEncoder.TouchAction) async throws {
            try await Task.sleep(until: start + .milliseconds(index * Self.stepMs))
            guard asTouchpad else {
                return try await session.sendControl(ScrcpyControlEncoder.injectTouch(
                    action: finger, pointerId: TrackpadScrollTranslator.fingerPointerId, x: Int32(Self.x),
                    y: Int32((CGFloat(Self.from) + step * CGFloat(index)).rounded()), screenWidth: UInt16(Self.width),
                    screenHeight: UInt16(Self.height), pressure: finger == .up ? 0 : 1, actionButton: 0, buttons: 0))
            }
            let dy = action == .move ? UInt32(bitPattern: Int32((step * 256).rounded())) : 0
            try await session.trackpad(.scroll(TouchpadScroll(
                action: action, x: UInt16(Self.x), y: UInt16(Self.from), width: UInt16(Self.width), height: UInt16(Self.height),
                dx: 0, dy: dy, timeMs: UInt64(1_000_000 + index * Self.stepMs))), old: [])
        }
        try await send(0, .begin, .down)
        for index in 1...Self.steps { try await send(index, .move, .move) }
        try await send(Self.steps, .end, .up)
    }

    private func report(_ went: [Way: [Int]]) throws {
        func median(_ way: Way) -> Double { Double((went[way] ?? []).sorted()[Self.rounds / 2]) }
        for way in Way.allCases {
            print("\(way.rawValue): \(Int(median(way))) pixels in the middle, in order \(went[way] ?? [])")
        }
        let finger = median(.finger)
        guard finger > Double(Self.distance) else { throw CheckFailure("the finger on the phone did not fling the list, so there is nothing to compare") }
        let off = (median(.touchpad) / finger - 1) * 100
        guard abs(off) <= 10 else { throw CheckFailure(String(format: "the touchpad goes %+.0f%% as far as the finger. Expected 10%% at most", off)) }
        print(String(format: "PASS: over %@ the touchpad differs from the finger by %+.0f%%", wifi ? "Wi-Fi" : "USB", off))
    }
}

/// Holds the newest picture and when it came.
final class NewestPicture: @unchecked Sendable {
    private let lock = NSLock()
    private var newest: CVPixelBuffer?
    private var came = ContinuousClock.now

    func set(_ picture: CVPixelBuffer) { lock.withLock { (newest, came) = (picture, .now) } }

    func picture() throws -> CVPixelBuffer {
        guard let picture = lock.withLock({ newest }) else { throw CheckFailure("no picture came") }
        return picture
    }

    /// Returns when no picture came for the time `quiet`, counted from now: the phone sends one only when something changes.
    func rest(_ quiet: Duration) async throws {
        let start = ContinuousClock.now
        for _ in 0..<100 {
            if ContinuousClock.now - max(start, lock.withLock { came }) > quiet { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw CheckFailure("the picture still moved after 5 s")
    }
}
