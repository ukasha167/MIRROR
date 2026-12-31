import Foundation
import MirrorDesk

extension LaunchCheck {
    /// Starts the share sheet's way to the Mac with nothing to send, over Calculator. It says so and ends by itself. After
    /// it, Calculator must have the keyboard again, and not the corner for drags, which is always on top.
    func keepsKeyboard(_ serial: String, on display: Int) async throws {
        try await FrontApp(adb: adb, serial: serial).require(Calculator.package, on: display)
        _ = try await shell(serial, "am start --display \(display) -a android.intent.action.SEND -t text/plain -n dev.mirror.companion/.mac.SendActivity")
        try await Task.sleep(for: .seconds(2))
        var focus = ""
        for _ in 0..<20 {
            focus = Self.focus(on: display, in: try await shell(serial, "dumpsys window displays"))
            if focus.contains("\(Calculator.package)/") { return print("ok: the app has the keyboard again after a share") }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw CheckFailure("after a share the keyboard belongs to \(focus.isEmpty || focus == "null" ? "no window" : "another window")")
    }

    private func shell(_ serial: String, _ command: String) async throws -> String {
        try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell", command]).stdout
    }

    private static func focus(on display: Int, in dump: String) -> String {
        var isHere = false
        for line in dump.split(separator: "\n") {
            if let name = line.range(of: "Display: mDisplayId=") { isHere = Int(line[name.upperBound...].prefix { $0.isNumber }) == display }
            if isHere, let value = line.range(of: "mCurrentFocus=") { return String(line[value.upperBound...]) }
        }
        return ""
    }
}
