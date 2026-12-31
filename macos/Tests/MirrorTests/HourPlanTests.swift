import Testing
@testable import MirrorDeskCLI

@Suite("The hour on a phone")
struct HourPlanTests {
    @Test("The same seed gives the same hour, every event comes, and none twice in a row")
    func plan() {
        var (one, two) = (HourPlan(seed: 7), HourPlan(seed: 7))
        let events = (0..<300).map { _ in one.next() }
        #expect(events == (0..<300).map { _ in two.next() })
        #expect(Set(events).count == HourPlan.Event.allCases.count)
        #expect(zip(events, events.dropFirst()).allSatisfy { $0 != $1 })
    }

    @Test("The report counts each reason once, and a step that works ends the row of failures")
    func report() {
        var report = HourReport()
        report.passed("drop")
        report.failed("drop", "no picture")
        report.failed("drop", "no picture")
        #expect(report.inARow == 2)
        report.passed("reopen")
        #expect(report.inARow == 0)
        #expect(report.text == "FAIL drop: 1 of 3\n    2 times: no picture\nok   reopen: 1 of 1")
    }

    @Test("Twenty apps and more to choose from, none twice")
    func apps() {
        #expect(Set(HourAppsCheck.packages).count == HourAppsCheck.packages.count && HourAppsCheck.packages.count >= HourAppsCheck.most)
        #expect(ownMemory() > 1 << 20)
    }
}
