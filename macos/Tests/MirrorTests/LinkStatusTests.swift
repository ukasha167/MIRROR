import Foundation
import Testing
@testable import MirrorLink

@Suite("Link states")
struct LinkStatusTests {
    private func run(_ events: [LinkEvent]) -> (state: LinkState, last: [LinkEffect]) {
        var status = LinkStatus(), effects: [LinkEffect] = []
        for event in events { (status, effects) = status.after(event) }
        return (status.state, effects)
    }

    private static let ready: [LinkEvent] = [.paired, .helperFound]
    private static let live = ready + [.sessionOpened]
    private static let reconnecting = live + [.health(.late), .health(.lost)]
    private static let onLoss: [LinkEffect] = [.dropIdleConnection, .search(.everywhere), .giveUpLater]

    @Test("Each step", arguments: [
        ([], .notSetUp, []),
        ([.pathsChanged], .notSetUp, []),
        ([.paired], .away, [.search(.everywhere)]),
        ([.paired, .searchFailed], .away, []),
        ([.paired, .pathsChanged], .away, [.search(.everywhere)]),
        (ready, .ready, []),
        (ready + [.pathsChanged], .ready, [.search(.cable)]),
        (ready + [.helperLost], .ready, [.search(.everywhere)]),
        (ready + [.helperLost, .searchFailed], .away, []),
        (ready + [.helperLost, .helperFound], .ready, []),
        (ready + [.health(.lost)], .ready, []),
        (live, .live, []),
        (live + [.pathsChanged], .live, [.search(.cable)]),
        (live + [.searchFailed], .live, []),
        (live + [.helperLost], .live, []),
        (live + [.health(.late)], .weak, []),
        (live + [.health(.late), .pathsChanged], .weak, [.search(.everywhere)]),
        (live + [.health(.late), .health(.good)], .live, []),
        (live + [.starved(true)], .weak, []),
        (live + [.starved(true), .health(.good)], .weak, []),
        (live + [.starved(true), .starved(false)], .live, []),
        (live + [.sessionsEnded], .ready, []),
        (live + [.helperLost, .sessionsEnded], .ready, [.search(.everywhere)]),
        (live + [.health(.lost)], .reconnecting, onLoss),
        (reconnecting, .reconnecting, onLoss),
        (reconnecting + [.health(.late)], .reconnecting, []),
        (reconnecting + [.searchFailed], .reconnecting, [.searchAgainSoon]),
        (reconnecting + [.pathsChanged], .reconnecting, [.search(.everywhere)]),
        (reconnecting + [.helperFound], .reconnecting, []),
        (reconnecting + [.helperFound, .health(.good)], .live, []),
        (reconnecting + [.health(.good)], .live, [.stopSearch]),
        (reconnecting + [.sessionsEnded], .away, []),
        (reconnecting + [.gaveUp], .away, [.stopSearch, .endSessions]),
        (reconnecting + [.gaveUp, .sessionsEnded], .away, []),
        (live + [.gaveUp], .live, []),
        (live + [.forgotten], .notSetUp, [.forgetEverything]),
        (reconnecting + [.paired], .away, [.search(.everywhere)]),
    ] as [([LinkEvent], LinkState, [LinkEffect])])
    func step(events: [LinkEvent], state: LinkState, effects: [LinkEffect]) {
        let result = run(events)
        #expect(result.state == state)
        #expect(result.last == effects)
    }

    @Test("Nearby: the Android app answers and the helper does not")
    func nearby() {
        #expect(run([.paired, .appLinkUp]).state == .nearby)
        #expect(run([.paired, .appLinkUp, .helperFound]).state == .ready)
        #expect(run(Self.ready + [.appLinkUp, .helperLost, .searchFailed]).state == .nearby)
        #expect(run([.paired, .appLinkUp, .appLinkDown]).state == .away)
    }
}
