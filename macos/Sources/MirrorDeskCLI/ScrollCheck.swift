import CoreMedia
import Foundation
import MirrorDesk
import MirrorLink
import MirrorRenderer

/// Measures how evenly a list moves under the trackpad: not how many pictures come, but how far the content goes in each refresh of the
/// Mac's screen. It plays a gesture into a real window, as macOS gives it, and compares the pictures.
///
/// It uses the list of all apps in the phone's Settings. It saves no picture, and prints numbers only.
@MainActor
struct ScrollCheck {
    enum Way: String { case usb = "the cable", wifi = "Wi-Fi", mac = "this Mac alone" }

    let way: Way
    /// The steps reach the phone in lumps, a fault that the check has to find.
    let isLumped: Bool
    /// Pictures a second that the phone is asked for.
    var rate: UInt8 = 60
    let gesture: ScrollGesture
    /// Where to save the numbers of each picture. For a closer look.
    let file: URL?

    private static let app = "com.android.settings"
    private static let size = CGSize(width: 1080, height: 2340)
    /// Two frames of the phone.
    private static let lump = 2.0 / 60

    func callAsFunction() async throws {
        let stage = ScrollStage()
        defer { stage.close() }
        let recorder = stage.recorder
        let list = try MadeList { recorder.came($0, drawn: $1) }
        stage.open(list)
        list.start()
        defer { list.stop() }
        try await Task.sleep(for: .seconds(1))
        _ = try await measure(stage)
    }

    func callAsFunction(adb: AdbClient, server: ScrcpyServer) async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server) {
            try await OwnTasks(adb: adb, serial: $0).requireClosed(Self.app)
        }
        let tasks = OwnTasks(adb: adb, serial: temporary.phone.serial)
        let stage = ScrollStage()
        let recorder = stage.recorder
        let player = LinkMediaPlayer(onPicture: { recorder.came($0, drawn: $1.seconds) }, onEvent: { _ in })
        var session: LinkSession?
        var problem: (any Error)?
        do {
            let opened = try await temporary.link.openSession(request, sink: player)
            session = opened
            if way == .wifi { try await temporary.link.moveSessions(to: .lastAddress) }
            try await run(stage, opened, FrontApp(adb: adb, serial: temporary.phone.serial), tasks)
        } catch { problem = error }
        await tasks.endAll()
        await session?.close()
        player.close()
        stage.close()
        do { try await temporary.remove() } catch { problem = problem ?? error }
        if let problem { throw problem }
    }

    private var request: OpenSession {
        OpenSession(session: UUID(), width: UInt16(Self.size.width), height: UInt16(Self.size.height), dpi: 420, maxFps: rate, systemBars: false, videoCodec: .h265,
                    bitRate: UInt32(NativeMirrorConfig(mode: Calculator.mode, serverPath: "", transport: way == .wifi ? .wifi : .usb).videoBitRate),
                    audioCodec: .none, startApp: Self.app)
    }

    private func run(_ stage: ScrollStage, _ session: LinkSession, _ front: FrontApp, _ tasks: OwnTasks) async throws {
        var display: Int?
        for await event in session.events {
            if case .opened(let opened) = event { display = Int(opened.displayId); break }
        }
        guard let display else { throw CheckFailure("the session ended before it named its display") }
        try await tasks.note(Self.app, on: display)
        func shell(_ command: String) async throws {
            try await front.require(Self.app, on: display)
            _ = try await ProcessCommandRunner().run(front.adb.adbPath, ["-s", front.serial, "shell", command])
        }
        // Both make processors slow, and pictures late.
        let saver = try await ProcessCommandRunner().run(front.adb.adbPath, ["-s", front.serial, "shell", "settings get global low_power"]).stdout
        if saver.hasPrefix("1") { print("note: battery saver is on, on the phone") }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { print("note: Low Power Mode is on, on this Mac") }
        // A list that is longer than the gestures.
        try await shell("am start --display \(display) -a android.settings.MANAGE_ALL_APPLICATIONS_SETTINGS")
        try await Task.sleep(for: .seconds(3))
        let source = PhoneList(session, size: Self.size)
        stage.open(source)
        // Away from the top, so that it can go both ways.
        for _ in 0..<2 { try await shell("input -d \(display) swipe 540 1900 540 500 150") }
        try await Task.sleep(for: .seconds(2))
        try await front.require(Self.app, on: display)
        let even = try await measure(stage)

        // The same steady movement by the trackpad and by a finger that Android makes itself.
        try await front.require(Self.app, on: display)
        let steady = try await stage.study(.steady, sent: isLumped ? .steady.lumped(every: Self.lump) : nil).study
        let pixels = Int(ScrollGesture.steadySpeed * ScrollGesture.steadyTime * steady.scale)
        let (high, low) = (1170 - pixels / 2, 1170 + pixels / 2)
        let time = Int(ScrollGesture.steadyTime * 1000)
        let own = try await stage.watch {
            for (from, to) in [(low, high), (high, low), (low, high), (high, low)] {
                try await shell("input -d \(display) swipe 540 \(from) 540 \(to) \(time)")
                try await Task.sleep(for: .seconds(1))
            }
        }
        print("")
        print("steady movement, \(pixels) pixels in \(ScrollGesture.steadyTime) s:")
        Self.line("trackpad, drawn by the phone", steady.drawn())
        Self.line("trackpad, on the Mac's screen", steady.onScreen())
        Self.line("finger on the phone, drawn", own.drawn())
        Self.line("finger on the phone, on the screen", own.onScreen())
        withExtendedLifetime(source) {}
        print("PASS: measured over \(way.rawValue)\(isLumped ? ", with steps in lumps" : ""). \(String(format: "%.1f", even))% uneven on the screen")
    }

    /// Returns the uneven share on the screen.
    private func measure(_ stage: ScrollStage) async throws -> Double {
        // The first movements on a phone that rested are worse than all later ones.
        _ = try await stage.study(.steady)
        let gesture = gesture.length < 40 ? gesture.twice : gesture
        let (study, detail) = try await stage.study(gesture, sent: isLumped ? gesture.lumped(every: Self.lump) : nil)
        try save(study)
        let known = study.pictures.count { $0.moved != nil }
        guard study.pictures.count > 100, known * 10 > study.pictures.count * 9 else {
            throw CheckFailure("the movement is known for \(known) of \(study.pictures.count) pictures. Expected more than 90% of 100 or more")
        }
        let lag = study.lag()
        let (touch, fling) = (study.onScreen(isDrag: true, lag: lag ?? 0), study.onScreen(isDrag: false, lag: lag ?? 0))
        print(String(format: "%d pictures, movement known for %.1f%%", study.pictures.count, Double(known) * 100 / Double(study.pictures.count)))
        print("fingers on the trackpad:")
        let stages = [
            ("the fingers", study.fingers(held: false)), ("as the Mac sends them", study.fingers(held: true)),
            ("drawn by the phone", study.drawn(isDrag: true, lag: lag ?? 0)), ("on the Mac's screen", touch),
        ]
        for (name, evenness) in stages { Self.line(name, evenness) }
        for (before, after) in zip(stages, stages.dropFirst()) where after.1.share > before.1.share + 5 {
            print(String(format: "  %.0f points come in here: %@", after.1.share - before.1.share, after.0))
        }
        if way != .mac {
            print("the phone's own fling:")
            Self.line("drawn by the phone", study.drawn(isDrag: false, lag: lag ?? 0))
            Self.line("on the Mac's screen", fling)
        }
        print("lag from the fingers to the screen: \(lag.map { "\(Int(($0 * 1000).rounded())) ms" } ?? "not known")")
        print("detail while it moves fast: \(detail.map { "\(Int(($0 * 100).rounded()))% of the still picture" } ?? "not known")")
        if way == .mac { print("PASS: measured on \(way.rawValue)\(isLumped ? ", with steps in lumps" : ""). \(String(format: "%.1f", touch.share))% uneven on the screen") }
        return touch.share
    }

    private static func line(_ name: String, _ evenness: ScrollStudy.Evenness) {
        print("  " + name.padding(toLength: 36, withPad: " ", startingAt: 0)
            + String(format: "%5.1f%% uneven of %d steps, %.1f%% of the way wrong", evenness.share, evenness.steps, evenness.wobbleShare))
    }

    private func save(_ study: ScrollStudy) throws {
        guard let file else { return }
        var text = "# picture: when drawn, when it came, pixels moved\n"
        for picture in study.pictures { text += String(format: "p\t%.6f\t%.6f\t%@\n", picture.drawn, picture.arrived, picture.moved.map(String.init) ?? "?") }
        text += "# screen: when shown, which picture\n"
        for shown in study.shown { text += String(format: "s\t%.6f\t%d\n", shown.time, shown.picture) }
        text += "# fingers: when sent, phase, points\n"
        for step in study.sent.steps { text += String(format: "f\t%.6f\t%@\t%.2f\n", step.time, step.phase.rawValue, step.dy) }
        try text.write(to: file, atomically: true, encoding: .utf8)
    }
}
