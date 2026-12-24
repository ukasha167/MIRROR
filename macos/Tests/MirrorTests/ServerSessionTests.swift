import AppKit
import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorRenderer

/// What a session leaves behind on the Mac and the phone (B3, B4, B9 in PLAN.md section 3).
@Suite(.timeLimit(.minutes(1)))
struct ServerSessionTests {
    final class States: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [ScrcpyStreamClient.StreamState] = []
        func add(_ s: ScrcpyStreamClient.StreamState) { lock.withLock { all.append(s) } }
        var failed: Bool { lock.withLock { all.contains { if case .failed = $0 { true } else { false } } } }
    }

    private func startVideo(_ phone: FakePhone, _ client: ScrcpyStreamClient) async throws {
        let config = NativeMirrorConfig(mode: .defaultDesk, serverPath: phone.server.path, soloApp: true)
        try await client.start(serial: "SER1", adbPath: phone.adbPath, options: config.streamOptions)
    }

    /// Server file paths in `adb push` calls, and in the commands that start a server.
    private func files(_ phone: FakePhone) -> (pushed: [String], started: [String]) {
        let calls = phone.calls
        return (calls.filter { $0.contains(" push ") }.compactMap { $0.split(separator: " ").last.map(String.init) },
                calls.compactMap { call in
                    call.split(separator: " ").first { $0.hasPrefix("CLASSPATH=") }.map { String($0.dropFirst(10)) }
                })
    }

    @Test("B9: a running clipboard session holds no adb forward")
    func controlForward() async throws {
        let phone = try FakePhone()
        defer { phone.shutDown() }
        let session = ScrcpyControlSession(adb: phone.adb, serial: "SER1", server: phone.server)
        try await session.start()
        #expect(phone.calls.contains { $0.contains("forward tcp:") })
        #expect(await eventually { phone.forwards.isEmpty })
        session.stop()
    }

    @Test("B9: a running mirror holds no adb forward")
    func videoForward() async throws {
        let phone = try FakePhone(video: true)
        defer { phone.shutDown() }
        let client = ScrcpyStreamClient()
        try await startVideo(phone, client)
        #expect(await eventually { phone.forwards.isEmpty })
        client.stop()
    }

    @Test("B4: sessions started together each use their own server file")
    func ownServerFile() async throws {
        let phone = try FakePhone()
        let mirror = try FakePhone(video: true)
        defer { phone.shutDown(); mirror.shutDown() }
        let a = ScrcpyControlSession(adb: phone.adb, serial: "SER1", server: phone.server)
        let b = ScrcpyControlSession(adb: phone.adb, serial: "SER1", server: phone.server)
        async let first: Void = a.start()
        async let second: Void = b.start()
        _ = try await (first, second)
        let (c, d) = (ScrcpyStreamClient(), ScrcpyStreamClient())
        async let third: Void = startVideo(mirror, c)
        async let fourth: Void = startVideo(mirror, d)
        _ = try await (third, fourth)
        // `start` can return before the fake adb has logged the command that starts the server.
        #expect(await eventually { files(phone).started.count == 2 && files(mirror).started.count == 2 })
        for (pushed, started) in [files(phone), files(mirror)] {
            #expect(pushed.count == 2)
            #expect(Set(pushed).count == 2)
            #expect(Set(pushed) == Set(started))
        }
        a.stop(); b.stop(); c.stop(); d.stop()
    }

    @Test("B3: a mirror tells the phone every second that the Mac is still there")
    func videoHeartbeat() async throws {
        let phone = try FakePhone(video: true)
        defer { phone.shutDown() }
        let client = ScrcpyStreamClient()
        try await startVideo(phone, client)
        #expect(await eventually { phone.calls.contains { $0.contains("client_timeout=10") } })
        #expect(await eventually(4) { phone.controlBytes.filter { $0 == 127 }.count >= 3 })
        client.stop()
    }

    @Test("B3: the clipboard session says so too")
    func controlHeartbeat() async throws {
        let phone = try FakePhone()
        defer { phone.shutDown() }
        let session = ScrcpyControlSession(adb: phone.adb, serial: "SER1", server: phone.server)
        try await session.start()
        #expect(await eventually { phone.calls.contains { $0.contains("client_timeout=") } })
        #expect(await eventually { phone.controlBytes.contains(127) })
        session.stop()
    }

    @Test("The server going away is reported, so the window reconnects instead of freezing")
    func cleanClose() async throws {
        let phone = try FakePhone(video: true)
        defer { phone.shutDown() }
        let client = ScrcpyStreamClient()
        let states = States()
        client.onStateChanged = { states.add($0) }
        try await startVideo(phone, client)
        #expect(await eventually { phone.controlBytes.contains(127) })
        phone.hangUp()
        #expect(await eventually { states.failed })
        client.stop()
    }
}

/// Cleanup at launch and at quit (B9).
@Suite(.timeLimit(.minutes(1)))
struct LeftoverTests {
    private func phoneWithForwards() throws -> FakePhone {
        let phone = try FakePhone()
        try phone.addForward(serial: "SER1", port: 1, target: "localabstract:scrcpy_4d52a01f")
        try phone.addForward(serial: "SER2", port: 2, target: "localabstract:scrcpy_4d520000")
        // A scrcpy window the user started, and a debugger's forward.
        try phone.addForward(serial: "SER1", port: 3, target: "localabstract:scrcpy_1d52a01f")
        try phone.addForward(serial: "SER1", port: 4, target: "tcp:5000")
        return phone
    }

    private let others = ["SER1 tcp:3 localabstract:scrcpy_1d52a01f", "SER1 tcp:4 tcp:5000"]

    @Test("Launch removes Mirror's old forwards on every phone and nobody else's")
    func launch() async throws {
        let phone = try phoneWithForwards()
        defer { phone.shutDown() }
        await phone.adb.removeOwnForwards()
        #expect(phone.forwards.sorted() == others)
    }

    @MainActor
    @Test("A quit event removes them before the process ends, once")
    func quit() throws {
        let phone = try phoneWithForwards()
        defer { phone.shutDown() }
        let center = NotificationCenter()
        var runs = 0
        let watcher = QuitWatcher(center: center) {
            runs += 1
            // The app gives up after 2 s, which all tests at once can use up.
            phone.adb.removeOwnForwardsNow(seconds: 20)
        }
        center.post(name: NSApplication.willTerminateNotification, object: nil)
        #expect(phone.forwards.sorted() == others)
        center.post(name: NSApplication.willTerminateNotification, object: nil)
        #expect(runs == 1)
        withExtendedLifetime(watcher) {}
    }

    @Test("Session names carry Mirror's mark and fit the server's 31-bit limit")
    func names() {
        let session = ServerSession(random: 0xA01F)
        #expect(session.socketName == "localabstract:scrcpy_4d52a01f")
        #expect(session.remoteFile == "/data/local/tmp/mirror-server-4d52a01f.jar")
        #expect(ServerSession(random: .max).scid <= 0x7FFF_FFFF)
        #expect(ServerSession.ownForward("SER1 tcp:99999 localabstract:scrcpy_4d52a01f") == nil)
        #expect(ServerSession.ownForward("") == nil)
    }
}
