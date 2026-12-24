import Foundation
import MirrorDesk
import MirrorRenderer

/// Measures the time from sending a touch to decoding the first frame it changed (spike S7 in
/// PLAN.md). It opens Calculator on a phone-size virtual display and presses the "5" key 40
/// times. The app's own reaction time is included. The Mac's drawing and screen refresh come on
/// top. Takes about 50 s per run.
struct LatencyCheck {
    let session: any WindowSession
    let adb: AdbClient
    let serverPath: String
    let phone: PhoneEndpoint
    /// How the touches travel, for the result.
    let route: String

    private let presses = 40

    /// The same over the new link. Needs the cable.
    static func overLink(adb: AdbClient, server: ScrcpyServer, wifi: Bool) async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server) {
            try await OwnTasks(adb: adb, serial: $0).requireClosed(Calculator.package)
        }
        do {
            let check = LatencyCheck(session: LinkWindowSession(link: temporary.link), adb: adb, serverPath: server.path,
                                     phone: temporary.phone, route: "the link on \(wifi ? "Wi-Fi" : "USB")")
            try await check { if wifi { try await temporary.link.moveSessions(to: .lastAddress) } }
        } catch {
            try? await temporary.remove()
            throw error
        }
        try await temporary.remove()
    }

    /// `prepare` runs once the app is open and before the first press.
    func callAsFunction(prepare: () async throws -> Void = {}) async throws {
        let tasks = await OwnTasks(adb: adb, serial: phone.serial)
        let calculator = Calculator(session: session, adb: adb, serial: phone.serial, tasks: tasks)
        do {
            try await run(calculator, prepare)
        } catch {
            await tasks.endAll()
            session.stop()
            throw error
        }
        await tasks.endAll()
        session.stop()
    }

    private func run(_ calculator: Calculator, _ prepare: () async throws -> Void) async throws {
        try await calculator.open(on: phone, serverPath: serverPath)
        try await prepare()

        var times: [Double] = []
        for _ in 0..<presses {
            // Uneven gaps, so presses do not line up with the phone's refresh.
            try await Task.sleep(for: .milliseconds(Int.random(in: 700...900)))
            if let time = try await calculator.press() { times.append(time / .milliseconds(1)) }
        }
        let missed = presses - times.count
        guard times.count >= presses * 9 / 10 else {
            throw CheckFailure("\(missed) of \(presses) presses changed nothing on screen")
        }
        times.sort()
        func at(_ share: Double) -> String { String(format: "%.0f", times[Int(Double(times.count - 1) * share)]) }
        print("PASS: touch to decoded frame via \(route), ms: fastest \(at(0)), median \(at(0.5)), "
            + "90th percentile \(at(0.9)), slowest \(at(1)); \(times.count) presses, \(missed) without a change")
    }
}
