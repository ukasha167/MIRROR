import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// The menu, the clipboard and file sending move to another way to the phone when the cable does.
@Suite("Following the cable", .timeLimit(.minutes(1)))
@MainActor
struct FollowCableTests {
    private struct Address: SavedPhoneStore {
        func loadAddress() -> String? { nil }
        func saveAddress(_ address: String) {}
    }

    /// `adb devices`, which the test changes. The first answer waits when `isSlow` is set.
    private final class Devices: CommandRunning, @unchecked Sendable {
        private let lock = NSLock()
        private var text = ""
        private var count = 0
        private var gate: CheckedContinuation<Void, Never>?
        private var isSlow = false

        var looks: Int { lock.withLock { count } }
        func show(_ new: String) { lock.withLock { text = new } }
        func holdNext() { lock.withLock { isSlow = true } }
        var isHeld: Bool { lock.withLock { gate != nil } }
        func letGo() { lock.withLock { () -> CheckedContinuation<Void, Never>? in defer { gate = nil }; return gate }?.resume() }

        func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
            guard arguments.first == "devices" else { return CommandResult(exitCode: 1, stdout: "") }
            let (answer, waits) = lock.withLock { () -> (String, Bool) in
                count += 1
                defer { isSlow = false }
                return (text, isSlow)
            }
            if waits { await withCheckedContinuation { done in lock.withLock { gate = done } } }
            return CommandResult(exitCode: 0, stdout: answer)
        }
    }

    private static let cable = "SER1 device usb:1X model:Fake\n"
    private static let wifi = "192.0.2.1:5555 device model:Fake\n"
    private let devices = Devices()
    private let adb = LinkFakeAdb()

    private func desk() -> DeskController {
        let desk = DeskController(adb: AdbClient(adbPath: "adb", runner: devices), server: nil,
                                  locator: { PhoneLocator(adb: $0, store: Address(), gateway: { nil }) })
        desk.clipboardEnabled = false
        return desk
    }

    @Test("A pulled cable moves the menu to Wi-Fi at once, and a plugged one back")
    func pulled() async {
        let desk = desk()
        devices.show(Self.cable + Self.wifi)
        await adb.show(Self.cable + Self.wifi)
        await desk.refresh()
        #expect(desk.phone?.transport == .usb)
        let watcher = Task { await desk.followCable(adb, clock: LinkTestClock()) }
        defer { watcher.cancel() }
        #expect(await linkEventually { await adb.isWatched })

        devices.show(Self.wifi)
        await adb.show(Self.wifi)
        #expect(await mainEventually { desk.phone?.transport == .wifi })
        devices.show(Self.cable + Self.wifi)
        await adb.show(Self.cable + Self.wifi)
        #expect(await mainEventually { desk.phone?.transport == .usb })
    }

    @Test("A phone that comes and goes on Wi-Fi starts no look, because a look connects to it")
    func wifiChanges() async {
        let desk = desk()
        devices.show(Self.cable)
        await adb.show(Self.cable)
        let watcher = Task { await desk.followCable(adb, clock: LinkTestClock()) }
        defer { watcher.cancel() }
        #expect(await linkEventually { await adb.isWatched })
        await adb.show(Self.cable + Self.wifi)
        await adb.show(Self.cable)
        // Unlike this one, so the two before it were read.
        await adb.show("")
        #expect(await mainEventually { devices.looks > 0 })
        #expect(devices.looks == 1)
    }

    @Test("A slow look that began on the cable does not end after a newer one")
    func order() async {
        let desk = desk()
        devices.show(Self.cable)
        devices.holdNext()
        let old = Task { await desk.refresh() }
        #expect(await mainEventually { devices.isHeld })
        devices.show(Self.wifi)
        let new = Task { await desk.refresh() }
        for _ in 0..<20 { await Task.yield() }
        devices.letGo()
        await old.value
        await new.value
        #expect(desk.phone?.transport == .wifi)
    }
}
