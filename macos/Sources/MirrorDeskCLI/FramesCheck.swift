import CoreGraphics
import CoreMedia
import Foundation
import MirrorDesk
import MirrorLink
import MirrorRenderer

/// Counts missed frames while Settings scrolls on a phone-size display, over the new link. It opens no window:
/// `FramePacing` works out what the Mac's screen would have shown. The time a picture takes from the decoder
/// to the screen is not in it. Replaces the phone's pairing.
struct FramesCheck {
    let adb: AdbClient
    let server: ScrcpyServer
    let wifi: Bool
    /// What the phone is asked for.
    let rate: UInt8
    let seconds: Int

    private static let app = "com.android.settings"

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server) {
            try await OwnTasks(adb: adb, serial: $0).requireClosed(Self.app)
        }
        let tasks = await OwnTasks(adb: adb, serial: temporary.phone.serial)
        let record = PictureRecord()
        let player = LinkMediaPlayer(onPicture: { _, time in record.add(time) }, onEvent: { _ in })
        var session: LinkSession?
        do {
            let opened = try await temporary.link.openSession(request, sink: player)
            session = opened
            if wifi { try await temporary.link.moveSessions(to: .lastAddress) }
            try await scroll(opened, temporary.phone.serial, tasks, record)
        } catch {
            await end(tasks, session, player)
            try? await temporary.remove()
            throw error
        }
        await end(tasks, session, player)
        try await temporary.remove()
        // For a closer look afterwards: one line per picture, arrival and drawing time in seconds.
        if let file = ProcessInfo.processInfo.environment["MIRROR_FRAMES_FILE"] {
            let lines = record.pictures.map { String(format: "%.6f\t%.6f\n", $0.arrived, $0.drawn) }
            try lines.joined().write(toFile: file, atomically: true, encoding: .utf8)
        }
        try report(record.pictures)
    }

    private var request: OpenSession {
        OpenSession(session: UUID(), width: 1080, height: 2340, dpi: 420, maxFps: rate, systemBars: false, videoCodec: .h265,
                    bitRate: UInt32(NativeMirrorConfig(mode: Calculator.mode, serverPath: "", transport: wifi ? .wifi : .usb).videoBitRate),
                    audioCodec: .none, startApp: Self.app)
    }

    private func end(_ tasks: OwnTasks, _ session: LinkSession?, _ player: LinkMediaPlayer) async {
        await tasks.endAll()
        await session?.close()
        player.close()
    }

    private func scroll(_ session: LinkSession, _ serial: String, _ tasks: OwnTasks, _ record: PictureRecord) async throws {
        var display: Int?
        for await event in session.events {
            if case .opened(let opened) = event { display = Int(opened.displayId); break }
        }
        guard let display else { throw CheckFailure("the session ended before it named its display") }
        try await tasks.note(Self.app, on: display)
        try await Task.sleep(for: .seconds(2))
        record.start()
        // Down first: up answers a call on many phones.
        let swipes = "input -d \(display) swipe 500 300 500 900 180; input -d \(display) swipe 500 900 500 300 180"
        let loop = FrontApp.loop(swipes, while: Self.app, on: display)
        // `timeout` ends it on the phone even when this program dies.
        let output = try await ProcessCommandRunner().run(
            adb.adbPath, ["-s", serial, "shell", "timeout \(seconds) sh -c '\(loop)'; true"]).stdout
        record.stop()
        guard !output.contains(FrontApp.stopped) else {
            throw CheckFailure("another app came to the front, so the check stopped touching the screen")
        }
    }

    private func report(_ pictures: [FramePacing.Picture]) throws {
        let mode = CGDisplayCopyDisplayMode(CGMainDisplayID())?.refreshRate ?? 0
        let screen = mode > 0 ? mode : 60
        let pacing = FramePacing(pictures: pictures, beat: 1 / screen)
        guard pictures.count > seconds * 10 else { throw CheckFailure("only \(pictures.count) pictures in \(seconds) s") }
        func line(_ name: String, _ count: FramePacing.Count) {
            func share(_ part: Int) -> String { String(format: "%.2f%%", Double(part) * 100 / Double(max(count.beats, 1))) }
            print("\(name): \(String(format: "%.2f%%", count.bad)) not smooth (\(share(count.repeated)) repeated, \(share(count.jumped)) jumped)")
        }
        print(String(format: "%d pictures, %.1f per second while moving, %.2f%% drawn late by the phone, screen at %.0f",
                     pictures.count, pacing.rate, pacing.lateOnPhone, screen))
        line("shown as they arrive", pacing.count())
        line("held for two beats", pacing.count(hold: 2 / screen))
        for limit in [2, 3, 5] {
            let (count, wait) = pacing.countQueue(limit: limit)
            line("queue of \(limit), waits \(Int((wait * 1000).rounded())) ms", count)
        }
        print("PASS: counted over \(wifi ? "Wi-Fi" : "USB") at \(rate) per second")
    }
}

/// Notes the two times of each picture between `start` and `stop`.
private final class PictureRecord: @unchecked Sendable {
    private let lock = NSLock()
    private var noted: [FramePacing.Picture] = []
    private var running = false

    var pictures: [FramePacing.Picture] { lock.withLock { noted } }

    func start() { lock.withLock { running = true } }
    func stop() { lock.withLock { running = false } }

    func add(_ drawn: CMTime) {
        let now = CMClockGetTime(CMClockGetHostTimeClock()).seconds
        lock.withLock { if running { noted.append(.init(arrived: now, drawn: drawn.seconds)) } }
    }
}
