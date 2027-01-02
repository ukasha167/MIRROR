import Foundation
import MirrorDesk
@testable import MirrorDeskCLI
import Testing

/// Runs the phone's loop in this Mac's shell, with stand-ins for `dumpsys` and `input`. Mirror's corner for drags lies
/// above the app each time, and does not count.
struct FrontAppTests {
    /// Runs the loop. Look number n sees the n-th of `fronts` on display 57, and nothing after the last.
    private func run(_ fronts: [String], elsewhere: String = "com.example/.Other") throws -> [Substring] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (index, front) in fronts.enumerated() {
            try """
            Display #5 (activities from top to bottom):
                topResumedActivity=ActivityRecord{a1 u0 \(elsewhere) t1}
            Display #57 (activities from top to bottom):
                topResumedActivity=ActivityRecord{d4 u0 dev.mirror.companion/.share.CornerActivity t4}
                topResumedActivity=ActivityRecord{b2 u0 \(front) t2}
            Display #0 (activities from top to bottom):
                topResumedActivity=ActivityRecord{c3 u0 \(elsewhere) t3}

            """.write(to: folder.appendingPathComponent("look\(index)"), atomically: true, encoding: .utf8)
        }
        let loop = FrontApp.loop("input tap", while: "com.example.calculator", on: 57)
        #expect(!loop.contains("'"))
        let shell = Process()
        let output = Pipe()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.currentDirectoryURL = folder
        shell.arguments = ["-c", """
            : > looks; input() { echo "$1"; }
            dumpsys() { n=$(wc -l < looks | tr -d " "); echo >> looks; [ -f "look$n" ] && cat "look$n"; }
            \(loop)
            """]
        shell.standardOutput = output
        try shell.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        shell.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n")
    }

    private let own = "com.example.calculator/.Main"

    @Test("The loop stops touching when a call comes to the front")
    func call() throws {
        #expect(try run([own, own, "com.example.phone/.Call", own]) == ["tap", "tap", "stopped: another app is in front"])
    }

    @Test("The app in front on another display does not count, nor one whose name only starts the same")
    func others() throws {
        #expect(try run(["com.example.phone/.Call"], elsewhere: own) == ["stopped: another app is in front"])
        #expect(try run(["com.example.calculator2/.Main"]) == ["stopped: another app is in front"])
        #expect(try run([]) == ["stopped: another app is in front"])
    }

    @Test("The layout of an app is read from its display's block, front task first")
    func layout() {
        let dump = """
        Display #57 (activities from top to bottom):
          * Task{a1 #8 type=standard}
              CurrentConfiguration={1.15 410mcc1mnc [en_US] ldltr sw700dp w1000dp h700dp 262dpi nrm long}
          * Task{b2 #9 type=standard}
              CurrentConfiguration={1.15 410mcc1mnc [en_US] ldltr sw411dp w411dp h891dp 420dpi nrm long}
        Display #0 (activities from top to bottom):
              CurrentConfiguration={1.15 410mcc1mnc [en_US] ldltr sw457dp w457dp h990dp 378dpi nrml long}
        """
        let wide = AppLayout(onDisplay: 57, in: dump), own = AppLayout(onDisplay: 0, in: dump)
        #expect(wide?.width == 1000 && wide?.dpi == 262 && own?.width == 457 && own?.dpi == 378)
        #expect(AppLayout(onDisplay: 5, in: dump) == nil && AppLayout(onDisplay: 7, in: "Display #7 (empty)") == nil)
    }

    /// On 2027-01-01 the phone left USB during the hour check, and the check blamed another app.
    @Test("A phone that adb lost is not reported as another app in front")
    func lostPhone() async {
        let lost = CommandResult(exitCode: 1, stdout: "", stderr: "adb: device 'SER1' not found\n")
        let front = FrontApp(adb: AdbClient(adbPath: "adb"), serial: "SER1", runner: Always(result: lost))
        let error = await #expect(throws: CheckFailure.self) { try await front.require("com.example.calculator", on: 57) }
        #expect(error?.description == "adb does not reach the phone (exit code 1, expected 0), so nothing was touched")
    }

    @Test("Another app in front is still reported as that")
    func otherApp() async {
        let dump = "Display #57 (activities from top to bottom):\n    topResumedActivity=ActivityRecord{b2 u0 com.example.phone/.Call t2}\n"
        let front = FrontApp(adb: AdbClient(adbPath: "adb"), serial: "SER1", runner: Always(result: CommandResult(exitCode: 0, stdout: dump)))
        let error = await #expect(throws: CheckFailure.self) { try await front.require("com.example.calculator", on: 57) }
        #expect(error?.description.contains("not in front any more") == true)
    }

    private struct Always: CommandRunning {
        let result: CommandResult
        func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult { result }
    }
}
