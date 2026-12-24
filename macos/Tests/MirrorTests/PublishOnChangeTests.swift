import Combine
import Foundation
import Testing
@testable import MirrorDesk

/// The app checks for the phone every 5 s. Every published change redraws the menu bar icon,
/// so a check that finds nothing new must publish nothing.
@MainActor
struct PublishOnChangeTests {
    /// Answers `adb devices -l` with whatever `devices` holds now.
    final class ChangingRunner: CommandRunning, @unchecked Sendable {
        private let lock = NSLock()
        private var current: String
        init(_ devices: String) { current = devices }
        var devices: String {
            get { lock.withLock { current } }
            set { lock.withLock { current = newValue } }
        }

        func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
            CommandResult(exitCode: 0, stdout: arguments == ["devices", "-l"] ? devices : "")
        }
    }

    private static let cable = "List of devices attached\nSER1 device usb:1048576X model:Pixel_7_Pro transport_id:1\n"

    private func controller(_ runner: ChangingRunner) -> DeskController {
        let desk = DeskController(
            adb: AdbClient(adbPath: "adb", runner: runner), server: ScrcpyServer(path: "/dev/null", version: "4.1"),
            locator: { PhoneLocator(adb: $0, store: MemoryPhoneStore(), gateway: { nil }) })
        desk.clipboardEnabled = false
        return desk
    }

    /// How many times the menu bar would redraw while `body` runs.
    private func redraws(of desk: DeskController, _ body: () async -> Void) async -> Int {
        var count = 0
        let watching = desk.objectWillChange.sink { count += 1 }
        await body()
        watching.cancel()
        return count
    }

    @Test("Checks that find the same phone publish nothing")
    func samePhone() async {
        let desk = controller(ChangingRunner(Self.cable))
        await desk.refresh()
        #expect(desk.phone?.serial == "SER1")
        #expect(desk.status == "Ready")
        #expect(await redraws(of: desk) { for _ in 0..<3 { await desk.refresh() } } == 0)
    }

    @Test("Checks that keep finding no phone publish nothing")
    func stillNoPhone() async {
        let desk = controller(ChangingRunner("List of devices attached\n"))
        await desk.refresh()
        #expect(desk.status.hasPrefix("No phone found"))
        #expect(await redraws(of: desk) { for _ in 0..<3 { await desk.refresh() } } == 0)
    }

    @Test("Pulling the cable and plugging it in again still reaches the menu")
    func phoneLeavesAndReturns() async {
        let runner = ChangingRunner(Self.cable)
        let desk = controller(runner)
        await desk.refresh()
        runner.devices = "List of devices attached\n"
        #expect(await redraws(of: desk) { await desk.refresh() } > 0)
        #expect(desk.phone == nil)
        runner.devices = Self.cable
        #expect(await redraws(of: desk) { await desk.refresh() } > 0)
        #expect(desk.phone?.serial == "SER1")
        #expect(desk.status == "Ready")
    }
}
