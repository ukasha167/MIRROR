import Foundation
import MirrorDesk

/// The app tasks a check starts itself. The phone's owner may have the same apps open, and those stay as
/// they are: a check either refuses to start, or starts a new task beside the owner's. It ends only its own,
/// by their numbers.
@MainActor
final class OwnTasks {
    struct Own: Equatable {
        let id: Int
        let package: String
        /// Where the check started it.
        let display: Int
    }

    private struct Start {
        let package: String
        let display: Int
        /// Tasks from before, which are not ours.
        let before: Set<Int>
    }

    private let adb: AdbClient
    private let serial: String
    private var starts: [Start] = []
    private var started: [Own] = []

    init(adb: AdbClient, serial: String) { (self.adb, self.serial) = (adb, serial) }

    private func shell(_ arguments: String...) async throws -> String {
        try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell"] + arguments).stdout
    }

    private func dump() async throws -> String { try await shell("dumpsys", "activity", "activities") }

    /// Tasks by display. What is not ours is only compared, never printed.
    private static func places(_ dump: String) -> [Int: [Int]] {
        let displays = dump.components(separatedBy: "\nDisplay #").compactMap { Int($0.prefix { $0.isNumber }) }
            + (dump.hasPrefix("Display #") ? [Int(dump.dropFirst(9).prefix { $0.isNumber }) ?? 0] : [])
        return Dictionary(displays.map { ($0, DeskTasks.parse(dump, displayId: $0).map(\.id)) }, uniquingKeysWith: { first, _ in first })
    }

    private func places() async throws -> [Int: [Int]] { Self.places(try await dump()) }

    /// Throws when `package` has a task on any display. Android would bring that one to the check's display,
    /// and the touches would land in what the owner has open. Call it before anything changes on the phone.
    func requireClosed(_ package: String) async throws {
        guard let isOpen = DeskTasks.holds(package, in: try await dump()) else {
            throw CheckFailure("cannot read which apps are open on the phone, so nothing was started there")
        }
        guard !isOpen else {
            throw CheckFailure("\(package) is open on the phone, and this check would take it over. "
                + "Close that app on the phone (swipe it away in Recents), then run this again.")
        }
    }

    /// Notes the task of `package` that the check just opened on `display`, after `requireClosed` passed.
    /// Waits up to 2.5 s for it. `endAll` looks for it once more.
    func note(_ package: String, on display: Int) async throws {
        starts.append(Start(package: package, display: display, before: []))
        for _ in 0..<50 {
            note(in: try await dump())
            if started.contains(where: { $0.package == package && $0.display == display }) { return }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func note(in dump: String) {
        for start in starts {
            for task in DeskTasks.parse(dump, displayId: start.display)
            where task.package == start.package && !start.before.contains(task.id) && !started.contains(where: { $0.id == task.id }) {
                started.append(Own(id: task.id, package: task.package, display: start.display))
            }
        }
    }

    /// Starts `component` as a new task on `display`, and returns when it is in front.
    func start(_ component: String, on display: Int, action: String = "android.intent.action.MAIN") async throws -> Int {
        let package = String(component.prefix { $0 != "/" })
        let before = Set(try await places().values.joined())
        starts.append(Start(package: package, display: display, before: before))
        // NEW_TASK and MULTIPLE_TASK: a task of the owner stays where it is.
        _ = try await shell("am", "start", "--display", "\(display)", "-f", "0x18000000", "-a", action, "-n", component)
        for _ in 0..<50 {
            let dump = try await dump()
            // Also when another app, such as a call, is in front of it: it is ours to end.
            note(in: dump)
            if let task = DeskTasks.parse(dump, displayId: display).first, !before.contains(task.id), task.package == package,
               PhoneApps.front(onDisplay: display, in: dump)?.hasPrefix(package + "/") == true {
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

    func isFirst(_ task: Int, on display: Int) async throws -> Bool { Self.first(on: display, in: try await dump()) == task }

    /// The task in front, the home screen included: an app behind it may be the only app there is.
    static func first(on display: Int, in dump: String) -> Int? {
        ("\n" + dump).components(separatedBy: "\nDisplay #").first { $0.hasPrefix("\(display) ") }?
            .split(separator: "\n").first { $0.hasPrefix("  * Task{") }.flatMap { DeskTasks.taskNumber(in: $0) }
    }

    /// Those that still run.
    func left() async throws -> [Int] {
        let all = Set(try await places().values.joined())
        return started.map(\.id).filter(all.contains)
    }

    /// Ends what this check started and nothing else. Call it before the session stops, because Android
    /// moves the apps of a closing display to the phone's own one.
    func endAll() async {
        guard !starts.isEmpty else { return }
        guard let dump = try? await dump() else {
            return print("note: \(starts.map(\.package).joined(separator: ", ")) may stay open on the phone, which did not answer")
        }
        note(in: dump)
        for task in started where Self.places(dump).values.contains(where: { $0.contains(task.id) }) {
            guard Self.mayEnd(task, dump) else {
                print("note: \(task.package) stays open, because someone uses it on the phone now")
                continue
            }
            _ = try? await ProcessCommandRunner().run(adb.adbPath, DeskTasks.removeArguments(serial: serial, taskId: task.id))
        }
        try? await Task.sleep(for: .milliseconds(500))
    }

    /// Ends one that the check itself brought to the front of the locked phone, where `endAll` leaves it alone.
    func end(_ task: Int) async throws {
        guard started.contains(where: { $0.id == task }) else { throw CheckFailure("task \(task) is not ours") }
        _ = try await ProcessCommandRunner().run(adb.adbPath, DeskTasks.removeArguments(serial: serial, taskId: task))
    }

    /// False when the owner took the task over: it left a display that still exists, or it is what the
    /// phone itself shows now. A display that closed moved it, and then it is still ours.
    static func mayEnd(_ task: Own, _ dump: String) -> Bool {
        let places = places(dump)
        if let own = places[task.display] { return own.contains(task.id) }
        return !(places[0]?.first == task.id && PhoneApps.front(onDisplay: 0, in: dump)?.hasPrefix(task.package + "/") == true)
    }
}
