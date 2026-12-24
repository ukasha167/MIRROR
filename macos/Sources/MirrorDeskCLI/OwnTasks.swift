import Foundation
import MirrorDesk

/// The apps a check starts itself, as new tasks beside any the phone's owner has open. It ends only those.
@MainActor
final class OwnTasks {
    private let adb: AdbClient
    private let serial: String
    private var started: [Int] = []

    init(adb: AdbClient, serial: String) { (self.adb, self.serial) = (adb, serial) }

    private func shell(_ arguments: String...) async throws -> String {
        try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell"] + arguments).stdout
    }

    private func dump() async throws -> String { try await shell("dumpsys", "activity", "activities") }

    /// Tasks by display. What is not ours is only compared, never printed.
    private func places() async throws -> [Int: [Int]] {
        let dump = try await dump()
        let displays = dump.components(separatedBy: "\nDisplay #").compactMap { Int($0.prefix { $0.isNumber }) }
            + (dump.hasPrefix("Display #") ? [Int(dump.dropFirst(9).prefix { $0.isNumber }) ?? 0] : [])
        return Dictionary(displays.map { ($0, DeskTasks.parse(dump, displayId: $0).map(\.id)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Starts `component` as a new task on `display`, and returns when it is in front.
    func start(_ component: String, on display: Int) async throws -> Int {
        let before = Set(try await places().values.joined())
        // NEW_TASK and MULTIPLE_TASK: a task of the owner stays where it is.
        _ = try await shell("am", "start", "--display", "\(display)", "-f", "0x18000000", "-a", "android.intent.action.MAIN",
                            "-c", "android.intent.category.LAUNCHER", "-n", component)
        let package = component.prefix { $0 != "/" } + "/"
        for _ in 0..<50 {
            let dump = try await dump()
            if let task = DeskTasks.parse(dump, displayId: display).first, !before.contains(task.id), task.package + "/" == package,
               PhoneApps.front(onDisplay: display, in: dump)?.hasPrefix(package) == true {
                started.append(task.id)
                // The app draws its first picture.
                try await Task.sleep(for: .seconds(1))
                return task.id
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw CheckFailure("\(component) did not open in front as a new task")
    }

    /// Waits until the activity in front starts with `wanted`.
    func expect(_ wanted: String, on display: Int, _ moment: String) async throws {
        for _ in 0..<50 {
            if PhoneApps.front(onDisplay: display, in: try await dump())?.hasPrefix(wanted) == true { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw CheckFailure("\(moment): expected \(wanted) in front, and something else is")
    }

    func display(of task: Int) async throws -> Int? { try await places().first { $0.value.contains(task) }?.key }

    func isFirst(_ task: Int, on display: Int) async throws -> Bool { try await places()[display]?.first == task }

    /// Those that still run.
    func left() async throws -> [Int] {
        let all = Set(try await places().values.joined())
        return started.filter(all.contains)
    }

    func endAll() async {
        for task in (try? await left()) ?? [] {
            _ = try? await ProcessCommandRunner().run(adb.adbPath, DeskTasks.removeArguments(serial: serial, taskId: task))
        }
        try? await Task.sleep(for: .milliseconds(500))
    }
}
