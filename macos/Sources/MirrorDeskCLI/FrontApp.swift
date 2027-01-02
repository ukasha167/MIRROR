import Foundation
import MirrorDesk

/// Looks which app is in front before a check touches the screen. Android can put another app on a
/// check's display at any time: an incoming call opened over Calculator there on 2026-12-24.
struct FrontApp {
    let adb: AdbClient
    let serial: String
    var runner: any CommandRunning = ProcessCommandRunner()

    /// The activity in front, such as `com.example/.Main`. Takes about 100 ms.
    func activity(on display: Int) async throws -> String? {
        let dump = try await runner.run(adb.adbPath, ["-s", serial, "shell", "dumpsys", "activity", "activities"])
        guard dump.exitCode == 0 else {
            throw CheckFailure("adb does not reach the phone (exit code \(dump.exitCode), expected 0), so nothing was touched")
        }
        return PhoneApps.front(onDisplay: display, in: dump.stdout)
    }

    /// Throws unless `package` is in front. The error does not name the other app, which is the owner's.
    func require(_ package: String, on display: Int?) async throws {
        guard let display else { throw CheckFailure("the phone named no display, so nothing was touched") }
        guard try await activity(on: display)?.hasPrefix(package + "/") == true else {
            throw CheckFailure("\(package) is not in front any more, so the check stopped touching the screen")
        }
    }

    /// What `loop` prints when it ends by itself.
    static let stopped = "stopped: another app is in front"

    /// A command for the phone's shell that repeats `command` while `package` is in front on `display`.
    /// It holds no single quote, so it fits in `sh -c '...'`. `scripts/perf.sh` has the same loop.
    static func loop(_ command: String, while package: String, on display: Int) -> String {
        """
        front() { case "$(dumpsys activity activities | sed -n "/^Display #\(display) /,/^Display #/p" | \
        grep topResumedActivity= | grep -vF " \(PhoneApps.corner) " | head -n 1)" in *" \(package)/"*) return 0;; esac; return 1; }; \
        while front; do \(command); done; echo "\(stopped)"
        """
    }
}
