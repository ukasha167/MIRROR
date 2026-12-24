import Foundation
@testable import MirrorDesk
@testable import MirrorDeskCLI
import Testing

/// Which app tasks a check on a real phone may start over and end. A script stands in for adb.
@MainActor
@Suite("Checks on a phone leave the owner's apps alone", .timeLimit(.minutes(1)))
struct OwnTasksTests {
    /// Answers each look at the tasks with the next of `dumps`, and stays with the last.
    final class Phone {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mirror-\(UUID().uuidString)")
        var adb: AdbClient { AdbClient(adbPath: folder.appendingPathComponent("adb").path) }

        init(_ dumps: String...) throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (index, dump) in dumps.enumerated() {
                try dump.write(to: folder.appendingPathComponent("dump\(index)"), atomically: true, encoding: .utf8)
            }
            try """
            #!/bin/sh
            cd '\(folder.path)' || exit 1
            echo "$*" >> log
            case "$*" in
              "devices -l") echo "SER1 device usb:1 model:Fake" ;;
              *"dumpsys activity activities")
                n=$(cat looks 2>/dev/null || echo 0)
                [ -f "dump$((n + 1))" ] && echo $((n + 1)) > looks
                cat "dump$n" ;;
            esac
            """.write(to: folder.appendingPathComponent("adb"), atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: adb.adbPath)
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        var calls: [String] {
            ((try? String(contentsOf: folder.appendingPathComponent("log"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
        /// What was more than a look.
        var changes: [String] { calls.filter { $0 != "devices -l" && !$0.hasSuffix("shell dumpsys activity activities") } }
    }

    private static let calculator = "com.google.android.calculator"

    private static func task(_ id: Int, _ package: String, front: Bool = false) -> String {
        """
          * Task{a\(id) #\(id) type=standard A=10001:\(package) U=0 visible=\(front) sz=1}
        \(front ? "    topResumedActivity=ActivityRecord{b\(id) u0 \(package)/.Main t\(id)}\n" : "")    * Hist  #0: ActivityRecord{b\(id) u0 \(package)/.Main t\(id)}
        """
    }

    /// The lines at the end are about the whole phone, and may name an app that has closed.
    private static func dump(own: [String]? = nil, phone: [String] = []) -> String {
        var lines = ["ACTIVITY MANAGER ACTIVITIES (dumpsys activity activities)"]
        if let own { lines += ["Display #57 (activities from top to bottom):"] + own }
        lines += ["Display #0 (activities from top to bottom):"] + phone
        return (lines + ["", "  mLastPausedActivity: ActivityRecord{c9 u0 com.example.closed/.Main t9}", ""]).joined(separator: "\n")
    }

    @Test("An app behind the home screen is not in front, also when it is the only app")
    func behindHome() {
        let home = "  * Task{a1 #1 type=home U=0 visible=true sz=1}\n    * Task{a2 #2 type=home A=10160:launcher U=0 sz=1}"
        let app = Self.task(7, Self.calculator)
        #expect(OwnTasks.first(on: 0, in: Self.dump(own: [app], phone: [home, app])) == 1)
        #expect(OwnTasks.first(on: 0, in: Self.dump(phone: [app, home])) == 7)
        #expect(OwnTasks.first(on: 57, in: Self.dump(phone: [home])) == nil)
    }

    @Test("A task is found on any display, by its activities or its affinity")
    func holds() {
        let dump = Self.dump(own: [Self.task(1, "com.example.mail")], phone: [
            """
              * Task{a2 #2 type=standard A=10160:affinity.name U=0 visible=false sz=2}
                * Hist  #1: ActivityRecord{b2 u0 com.example.pay/.Card t2}
                * Hist  #0: ActivityRecord{b3 u0 com.example.shop/.Main t2}
              * Task{a4 #4 type=undefined U=0 visible=false sz=1}
                * Task{a5 #5 type=standard A=10002:com.example.empty U=0 visible=false sz=0}
            """,
        ])
        for package in ["com.example.mail", "com.example.pay", "com.example.shop", "com.example.empty"] {
            #expect(DeskTasks.holds(package, in: dump) == true, "\(package)")
        }
        for package in ["com.example", "com.example.mail2", "com.example.closed", "affinity"] {
            #expect(DeskTasks.holds(package, in: dump) == false, "\(package)")
        }
        #expect(DeskTasks.holds("com.example.mail", in: "") == nil)
        #expect(DeskTasks.holds("com.example.mail", in: "error: device offline") == nil)
    }

    private nonisolated static let checks: [(name: String, run: @Sendable (AdbClient, PhoneEndpoint) async throws -> Void)] = {
        let server = ScrcpyServer(path: "/dev/null", version: "5.2")
        return [
            ("latency-check", { adb, phone in
                try await LatencyCheck(session: ScrcpyWindowSession(adbPath: adb.adbPath), adb: adb, serverPath: "/dev/null", phone: phone, route: "USB")()
            }),
            ("latency-check link", { adb, _ in try await LatencyCheck.overLink(adb: adb, server: server, wifi: false) }),
            ("link-check", { adb, _ in try await LinkCheck(adb: adb, server: server)() }),
            ("home-check", { adb, _ in try await HomeCheck(adb: adb, server: server, folder: nil)() }),
            ("stream-check", { adb, phone in
                try await StreamCheck(adb: adb, server: server, phone: phone, mode: .defaultDesk, package: "com.google.android.calculator")()
            }),
            ("snapshot", { adb, phone in
                try await Snapshot(adb: adb, server: server, phone: phone, component: "com.google.android.calculator/.Main",
                                   file: URL(fileURLWithPath: "/dev/null"), size: (640, 400, 160), systemBars: false)()
            }),
        ]
    }()

    @Test("A check refuses while its app is open on the phone, and has changed nothing by then", arguments: checks.map(\.name))
    func refuses(_ name: String) async throws {
        let phone = try Phone(Self.dump(phone: [Self.task(3, Self.calculator)]))
        let run = try #require(Self.checks.first { $0.name == name }?.run)
        do {
            try await run(phone.adb, PhoneEndpoint(serial: "SER1", transport: .usb, model: "Fake"))
            Issue.record("it ran")
        } catch {
            #expect("\(error)".contains("Close that app on the phone"), "\(error)")
        }
        #expect(!phone.calls.isEmpty && phone.changes.isEmpty, "\(phone.changes)")
    }

    @Test("A list that cannot be read counts as open")
    func unreadable() async throws {
        let phone = try Phone("error: device offline")
        await #expect(throws: CheckFailure.self) { try await OwnTasks(adb: phone.adb, serial: "SER1").requireClosed(Self.calculator) }
    }

    @Test("An app that opened under a call is ended all the same, and the owner's own one is not")
    func underACall() async throws {
        let owners = Self.task(3, Self.calculator)
        let call = Self.task(8, "com.example.phone", front: true)
        let phone = try Phone(Self.dump(own: [], phone: [owners]), Self.dump(own: [call, Self.task(7, Self.calculator)], phone: [owners]))
        let tasks = OwnTasks(adb: phone.adb, serial: "SER1")
        await #expect(throws: CheckFailure.self) { try await tasks.start("\(Self.calculator)/.Main", on: 57) }
        await tasks.endAll()
        #expect(phone.changes.filter { $0.contains("stack") } == ["-s SER1 shell am stack remove 7"])
    }

    @Test("What a session opened is ended by its number")
    func noted() async throws {
        let phone = try Phone(Self.dump(own: []), Self.dump(own: [Self.task(7, Self.calculator, front: true), Self.task(8, "com.example.mail")]))
        let tasks = OwnTasks(adb: phone.adb, serial: "SER1")
        try await tasks.requireClosed(Self.calculator)
        try await tasks.note(Self.calculator, on: 57)
        await tasks.endAll()
        #expect(phone.changes == ["-s SER1 shell am stack remove 7"])
    }

    @Test("A task that the owner took over stays")
    func takenOver() {
        let own = OwnTasks.Own(id: 7, package: Self.calculator, display: 57)
        let (behind, front) = (Self.task(7, Self.calculator), Self.task(7, Self.calculator, front: true))
        #expect(OwnTasks.mayEnd(own, Self.dump(own: [behind])))
        // Its display closed, and it runs behind the owner's apps.
        #expect(OwnTasks.mayEnd(own, Self.dump(phone: [Self.task(3, "com.example.mail", front: true), behind])))
        #expect(!OwnTasks.mayEnd(own, Self.dump(own: [], phone: [behind])))
        #expect(!OwnTasks.mayEnd(own, Self.dump(phone: [front])))
    }
}
