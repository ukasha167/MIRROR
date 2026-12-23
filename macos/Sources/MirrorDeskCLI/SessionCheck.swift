import Foundation
import MirrorDesk
import MirrorRenderer

/// Checks on a real phone that sessions neither break each other nor outlive the Mac
/// (B3, B4 and B9 in PLAN.md). Takes about 20 s. Opens small virtual displays, no windows.
struct SessionCheck {
    let adb: AdbClient
    let server: ScrcpyServer
    let phone: PhoneEndpoint

    /// Beats once at the start and then never again, as if Wi-Fi had dropped. Its timeout
    /// differs from the real one, so its server is easy to tell apart in `ps`.
    private let silent = Heartbeat.Pace(interval: 3600, timeout: 11)

    private func run(_ args: [String]) async -> String {
        (try? await ProcessCommandRunner().run(adb.adbPath, args).stdout) ?? ""
    }

    /// Counts the servers themselves, not the `sh -c` that started each one.
    private func servers(_ pace: Heartbeat.Pace) async -> Int {
        await run(["-s", phone.serial, "shell", "ps", "-A", "-o", "ARGS"])
            .split(whereSeparator: \.isNewline)
            .filter { $0.hasPrefix("app_process") && $0.contains(pace.serverArgument) }.count
    }

    private func serverFiles() async -> Set<String> {
        Set(await run(["-s", phone.serial, "shell", "ls", "/data/local/tmp"])
            .split(whereSeparator: \.isNewline).map(String.init).filter { $0.hasPrefix("mirror-server-") })
    }

    private func start(_ pace: Heartbeat.Pace) async throws -> ScrcpyStreamClient {
        let mode = MirrorMode.desk(width: 640, height: 400, dpi: 160)
        var options = NativeMirrorConfig(mode: mode, serverPath: server.path, soloApp: true).streamOptions
        options.heartbeat = pace
        let client = ScrcpyStreamClient()
        try await client.start(serial: phone.serial, adbPath: adb.adbPath, maxSize: 0, options: options)
        return client
    }

    func callAsFunction() async throws {
        let before = await servers(.mirror)
        let oldFiles = await serverFiles()
        // B4: three pairs opened at the same moment. One pair in three used to lose a session.
        var clients: [ScrcpyStreamClient] = []
        for pair in 1...3 {
            async let a = start(.mirror)
            async let b = start(.mirror)
            clients += try await [a, b]
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let running = await servers(.mirror) - before
            guard running == clients.count else { fail("pair \(pair): \(running) of \(clients.count) servers running") }
            // Two stay open for the next part.
            if pair < 3 {
                clients.forEach { $0.stop() }
                clients = []
                try await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        print("ok: 3 pairs of sessions started together, all 6 ran")

        let quiet = try await start(silent)
        let clipboard = ScrcpyControlSession(adb: adb, serial: phone.serial, server: server)
        try await clipboard.start()
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let forwards = await run(["forward", "--list"]).split(whereSeparator: \.isNewline).compactMap(ServerSession.ownForward)
        guard forwards.isEmpty else { fail("\(forwards.count) adb forwards left while sessions run") }
        let files = await serverFiles().subtracting(oldFiles)
        guard files.isEmpty else { fail("server files left on the phone: \(files)") }
        print("ok: 4 sessions running, no adb forward and no server file left")

        guard await servers(silent) == 1 else { fail("the silent session ended too early") }
        try await Task.sleep(nanoseconds: 12_500_000_000)
        guard await servers(silent) == 0 else { fail("the phone still runs the session that went silent") }
        let alive = await servers(.mirror) - before
        guard alive == 2 else { fail("\(alive) of 2 sessions with a heartbeat still run") }
        guard await servers(.clipboard) >= 1 else { fail("the clipboard session ended") }
        print("ok: the silent session ended, those with a heartbeat run on")

        (clients + [quiet]).forEach { $0.stop() }
        clipboard.stop()
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let left = await servers(.mirror) - before
        guard left == 0 else { fail("\(left) servers left after stop") }
        print("PASS: sessions end with the Mac on \(phone.serial)")
    }
}
