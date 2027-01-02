import Foundation
import MirrorDesk
import MirrorLink

/// An hour of random network events on a real phone while Calculator is open in a session. After each event a touch has
/// to change the picture, and the phone may hold one session only. Needs the cable and Wi-Fi in the same network.
///
/// It cannot join the phone's hotspot or change the Mac's network: do that by hand.
struct HourCheck {
    let adb: AdbClient
    let server: ScrcpyServer
    let minutes: Int
    let seed: UInt64

    /// The picture has to be back after this.
    private static let limit = Duration.seconds(20)
    private static let wifiPause = 8
    /// More than this between the fifth minute and the end is a leak.
    private static let mostGrowth: UInt64 = 60 << 20

    /// One window's session with its own Calculator.
    private struct Open {
        let session: LinkWindowSession
        let calculator: Calculator
        let tasks: OwnTasks

        func close() async {
            await tasks.endAll()
            session.stop()
        }
    }

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server) {
            try await OwnTasks(adb: adb, serial: $0).requireClosed(Calculator.package)
        }
        let traces = PhoneTraces(adb: adb, serial: temporary.phone.serial)
        var report = HourReport()
        print("seed \(seed), \(minutes) min")
        do {
            try await run(temporary, traces, &report)
        } catch {
            try? await temporary.remove()
            print(report.text)
            throw error
        }
        try await temporary.remove()
        try await Task.sleep(for: .seconds(1))
        let left = try await traces.leftovers()
        print(report.text)
        guard left.isEmpty else { throw CheckFailure("left behind: \(left.joined(separator: ", "))") }
        guard report.problems.isEmpty else { throw CheckFailure("\(report.problems.count) events went wrong") }
        print("PASS: \(minutes) min of network events, a live picture after each, nothing left on the phone")
    }

    private func run(_ temporary: TemporaryLink, _ traces: PhoneTraces, _ report: inout HourReport) async throws {
        var open = try await self.open(temporary)
        var plan = HourPlan(seed: seed)
        let start = ContinuousClock.now, end = start + .seconds(minutes * 60)
        var early: UInt64?
        while .now < end {
            let event = plan.next()
            do {
                if event == .reopen {
                    await open.close()
                    try await Task.sleep(for: .seconds(2))
                    guard try await traces.sessionServers() == 0 else { throw CheckFailure("the closed window's session still runs on the phone") }
                    open = try await self.open(temporary)
                } else {
                    try await perform(event, open.session, temporary)
                }
                try await isAlive(open)
                let servers = try await traces.sessionServers()
                guard servers == 1 else { throw CheckFailure("\(servers) sessions run on the phone, expected 1") }
                report.passed(event.rawValue)
            } catch {
                report.failed(event.rawValue, describe(error))
                print("\(Self.time(since: start)) FAIL \(event.rawValue): \(describe(error))")
                guard report.inARow < 3 else {
                    await open.close()
                    throw CheckFailure("three events in a row went wrong, so the run ended early")
                }
            }
            if early == nil, .now - start > .seconds(300) {
                early = ownMemory()
                print("\(Self.time(since: start)) memory \(ownMemory() >> 20) MB")
            }
            try await Task.sleep(for: .seconds(3))
        }
        await open.close()
        try await Task.sleep(for: .seconds(2))
        let now = ownMemory()
        print("memory at the end \(now >> 20) MB")
        if let early, now > early + Self.mostGrowth { report.failed("memory", "grew from \(early >> 20) to \(now >> 20) MB") }
    }

    private func open(_ temporary: TemporaryLink) async throws -> Open {
        let session = LinkWindowSession(link: temporary.link)
        let tasks = await OwnTasks(adb: adb, serial: temporary.phone.serial)
        let calculator = Calculator(session: session, adb: adb, serial: temporary.phone.serial, tasks: tasks)
        let open = Open(session: session, calculator: calculator, tasks: tasks)
        do { try await calculator.open(on: temporary.phone, serverPath: server.path) } catch {
            await open.close()
            throw error
        }
        return open
    }

    private func perform(_ event: HourPlan.Event, _ session: LinkWindowSession, _ temporary: TemporaryLink) async throws {
        switch event {
        case .drop:
            guard let session = session.session else { throw CheckFailure("the session ended") }
            await session.dropConnections()
        case .toWifi:
            try await waitForWifi(temporary.phone.serial)
            try await temporary.link.moveSessions(to: .lastAddress)
        case .toCable: try await temporary.link.moveSessions(to: .usb)
        case .wifiOff:
            // The phone itself turns Wi-Fi on again, also when this program or the cable is gone by then.
            let script = "nohup sh -c \"svc wifi disable; sleep \(Self.wifiPause); svc wifi enable\" >/dev/null 2>&1 &"
            _ = try await ProcessCommandRunner().run(adb.adbPath, ["-s", temporary.phone.serial, "shell", script])
            try await Task.sleep(for: .seconds(2))
        case .portReset:
            guard await UsbReset.run() else { throw CheckFailure("macOS refused to reset the USB port") }
        case .reopen: break
        }
    }

    /// Wi-Fi may still be off from the event before, and nobody can move there then.
    private func waitForWifi(_ serial: String) async throws {
        let end = ContinuousClock.now + Self.limit
        var problem = "the phone has no Wi-Fi address"
        repeat {
            let answer = try? await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell", "ip -4 addr show wlan0"])
            if answer?.stdout.contains("inet ") == true { return }
            // Without the cable's adb nobody can ask, and that says nothing about Wi-Fi.
            problem = answer?.exitCode == 0 ? "the phone has no Wi-Fi address" : "adb could not ask the phone for its Wi-Fi address"
            try await Task.sleep(for: .milliseconds(300))
        } while .now < end
        throw CheckFailure("after \(Self.limit): \(problem)")
    }

    /// A touch changes the picture again. The adb of the cable may be gone for a moment as well.
    private func isAlive(_ open: Open) async throws {
        let end = ContinuousClock.now + Self.limit
        var problem = "a touch changed nothing"
        repeat {
            do {
                if try await open.calculator.press() != nil { return }
                problem = "a touch changed nothing"
            } catch { problem = describe(error) }
            try await Task.sleep(for: .milliseconds(300))
        } while .now < end
        throw CheckFailure("after \(Self.limit): \(problem)")
    }

    static func time(since start: ContinuousClock.Instant) -> String {
        let seconds = Int((ContinuousClock.now - start) / .seconds(1))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}
