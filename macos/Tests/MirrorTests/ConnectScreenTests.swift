import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// Every row of the table in PLAN.md 7.2.
@Suite("Connect screen: what it says")
struct ConnectScreenTests {
    private static let name = "Pixel 7 Pro"
    private var now: Date { Date(timeIntervalSince1970: 1_798_200_000) }
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func screen(_ change: (inout ConnectFacts) -> Void) -> ConnectScreen? {
        var facts = ConnectFacts(phone: Self.name)
        change(&facts)
        return ConnectScreen(facts, now: now, calendar: utc, locale: Locale(identifier: "en_GB"))
    }

    private func away(_ failure: LinkFailure = .unreachable("no route"), _ change: (inout ConnectFacts) -> Void = { _ in }) -> ConnectScreen? {
        screen { $0.failure = failure; $0.waited = .seconds(6); change(&$0) }
    }

    @Test("While it connects, the name fills with each step that is done")
    func connecting() throws {
        var progress: [Double] = []
        for step in 0..<4 {
            let screen = try #require(screen {
                $0.isSearching = step == 0
                $0.isReachable = step > 0
                $0.session = [.none, .none, .starting, .opened][step]
            })
            #expect(screen.title == "Connecting to" && screen.name == Self.name && screen.background == .wallpaper && screen.action == nil && screen.text == "")
            progress.append(screen.progress)
        }
        #expect(progress == progress.sorted() && Set(progress).count == 4 && progress[0] == 0)
        #expect(screen { $0.session = .live } == nil)
    }

    @Test("After 4 s it says what it tries, after 10 s the likely reason with Try Again")
    func slow() throws {
        #expect(screen { $0.isSearching = true; $0.waited = .seconds(4) }?.text == "Looking on Wi-Fi")
        #expect(screen { $0.isSearching = true; $0.waited = .seconds(4); $0.cable = .ready }?.text == "Starting Mirror on the phone")
        #expect(screen { $0.isReachable = true; $0.waited = .seconds(4) }?.text == "Waiting for the picture")
        let late = try #require(screen { $0.isSearching = true; $0.waited = .seconds(10); $0.failure = .refused("x") })
        #expect(late.name == Self.name && late.text.hasPrefix("Plug in once.") && late.action == .tryAgain)
        #expect(screen { $0.isReachable = true; $0.waited = .seconds(10) }?.action == .tryAgain)
    }

    @Test("Not nearby")
    func notNearby() throws {
        let screen = try #require(away())
        #expect(screen.title == "Pixel 7 Pro is not nearby" && screen.text == "Bring it into this Wi-Fi, or connect the cable." && screen.action == .tryAgain && screen.background == .glass)
    }

    private var noon: Date { utc.date(bySettingHour: 12, minute: 0, second: 0, of: now)! }

    @Test("The time: today, yesterday, or the date")
    func times() {
        func text(_ ago: TimeInterval) -> String? {
            var facts = ConnectFacts(phone: Self.name)
            (facts.failure, facts.lastSeen) = (.notConnected, Date(timeInterval: ago, since: noon))
            return ConnectScreen(facts, now: noon, calendar: utc, locale: Locale(identifier: "en_GB"))?.text
        }
        #expect(text(-3600)?.hasPrefix("Last seen 11:00. Bring it") == true)
        #expect(text(-86400)?.hasPrefix("Last seen yesterday, 12:00. ") == true)
        #expect(text(-86400 * 5)?.contains("12:00") == false)
    }

    @Test("Each reason has its own words and one main button", arguments: [
        (LinkFailure.refused("x"), "Plug in once", nil),
        (.versionMismatch(phone: "2.0", mac: 1), "Plug in once", nil),
        (.localNetworkDenied, "macOS blocks Mirror", .allowLocalNetwork),
        (.macCertificateRefused(alert: 48), "Pair again", nil),
        (.helper(.helper("no space")), "Something went wrong", .tryAgain),
        (.silent(waitingFor: "Welcome", after: .seconds(5)), "Pixel 7 Pro is not nearby", .tryAgain),
    ] as [(LinkFailure, String, ConnectScreen.Action?)])
    func reasons(failure: LinkFailure, title: String, action: ConnectScreen.Action?) {
        #expect(away(failure)?.title == title)
        #expect(away(failure)?.action == action)
    }

    @Test("Networks: another one, one that keeps devices apart, none")
    func networks() {
        #expect(away { $0.network = .other }?.title == "Different Wi-Fi")
        #expect(away { $0.network = .other }?.action == .help(.networks))
        #expect(away { $0.network = .same }?.title == "Pixel 7 Pro is not nearby")
        #expect(away { $0.network = .same; $0.wasInThisNetwork = true }?.title == "This Wi-Fi blocks the connection")
        #expect(away { $0.network = .offline }?.title == "This Mac is offline")
        // macOS tells the reason itself, so no guess about the network comes before it.
        #expect(away(.localNetworkDenied) { $0.network = .other }?.title == "macOS blocks Mirror")
    }

    @Test("On the phone's hotspot the phone is there, so only the helper can be missing")
    func hotspot() {
        let old = LinkFailure.silent(waitingFor: "an answer from an old Wi-Fi address", after: .seconds(5))
        #expect(away(old) { $0.network = .hotspot }?.title == "Plug in once")
        #expect(away(.unreachable("no route")) { $0.network = .hotspot }?.title == "Plug in once")
        // Another person's phone with Mirror on it.
        #expect(away(.wrongPhoneCertificate(expected: "a", actual: "b")) { $0.network = .hotspot }?.title == "Pixel 7 Pro is not nearby")
    }

    @Test("Pairing that no longer fits: the button comes with the cable. A stranger at the old address is no reason")
    func pairAgain() {
        for failure in [LinkFailure.helper(.unpaired), .helper(.otherCertificate(expected: "a", actual: "b"))] {
            #expect(away(failure) { $0.cable = .ready }?.action == .pair)
            #expect(away(failure)?.action == nil && away(failure)?.text.contains("cable") == true)
        }
        let stranger = LinkFailure.wrongPhoneCertificate(expected: "a", actual: "b")
        #expect(away(stranger) { $0.network = .other }?.title == "Different Wi-Fi")
        #expect(away(stranger) { $0.network = .same }?.title == "Pair again")
    }

    @Test("What only the user can do at the cable, with a phone and without", arguments: [
        (ConnectFacts.Cable.chargingOnly, "The phone is only charging"), (.notAllowed, "Tap Allow on your phone"),
        (.neverUnlocked, "Unlock your phone once"), (.lost, "Plug the cable in again"), (.several, "Two phones are connected"),
        (.tooOld, "This Android is too old"),
    ])
    func cable(_ cable: ConnectFacts.Cable, title: String) {
        #expect(screen { $0.cable = cable }?.title == title)
        #expect(screen { $0.cable = cable; $0.phone = nil }?.title == title)
        // A phone that Wi-Fi reaches does not need the cable.
        #expect(screen { $0.cable = cable; $0.isReachable = true }?.title == "Connecting to")
        #expect(screen { $0.cable = cable; $0.session = .live } == nil)
    }

    @Test("The set-up: connect, three ticks, unplug")
    func setUp() throws {
        #expect(screen { $0.phone = nil }?.title == "Connect your phone")
        func states(_ setUp: ConnectFacts.SetUp) -> [ConnectScreen.Tick.State] {
            screen { $0.phone = nil; $0.cable = .ready; $0.setUp = setUp }?.ticks.map(\.state) ?? []
        }
        #expect(states(.step(.installing)) == [.working, .waiting, .waiting])
        #expect(states(.step(.pairing)) == [.done, .working, .waiting])
        #expect(states(.pictures) == [.done, .done, .working])
        #expect(states(.done) == [.done, .done, .done])
        // The picture is there already. The user still has to read that the cable may go.
        #expect(screen { $0.setUp = .done; $0.session = .live }?.text == "You can unplug the cable.")
        let failed = try #require(screen { $0.phone = nil; $0.cable = .ready; $0.setUp = .failed("No space.") })
        #expect(failed.text == "No space." && failed.action == .tryAgain && failed.secondAction == .copyDetails)
        #expect(screen { $0.phone = nil; $0.cable = .notAllowed; $0.setUp = .failed("adb: unauthorized") }?.title == "Tap Allow on your phone")
    }

    @Test("A forgotten phone does not come back by itself")
    func forgotten() {
        #expect(screen { $0.phone = nil; $0.cable = .ready; $0.pairsByItself = false }?.action == .pair)
    }

    @Test("A break shows nothing for a second, then Reconnecting, then the reason")
    func breaks() {
        #expect(screen { $0.session = .broken; $0.waited = .milliseconds(900) } == nil)
        let back = screen { $0.session = .broken; $0.isSearching = true; $0.waited = .seconds(1) }
        #expect(back?.title == "Reconnecting to" && back?.background == .picture)
        #expect(screen { $0.session = .broken; $0.failure = .refused("x"); $0.waited = .seconds(6) }?.title == "Plug in once")
    }

    @Test("Three failures in a row, a locked Mac, a missing file")
    func others() {
        #expect(screen { $0.isReachable = true; $0.failures = 2 }?.title == "Connecting to")
        let broken = screen { $0.isReachable = true; $0.failures = 3 }
        #expect(broken?.title == "Something went wrong" && broken?.secondAction == .copyDetails)
        #expect(screen { $0.isPaused = true; $0.isReachable = true }?.action == .resume)
        #expect(screen { $0.problem = "adb is missing" }?.text == "adb is missing")
    }

    @Test("Addresses and networks")
    func ranges() throws {
        let home = MacNetworks.Range(address: try #require(MacNetworks.number("192.168.1.20")), mask: 0xffff_ff00)
        let mac = MacNetworks(ranges: [home])
        #expect(mac.place(of: ["192.168.1.230"]) == .same && mac.place(of: ["10.0.0.4", "192.168.1.230"]) == .same)
        #expect(mac.place(of: ["10.0.0.4"]) == .other && mac.place(of: []) == .unknown && mac.place(of: ["phone.local"]) == .unknown)
        #expect(MacNetworks(ranges: []).place(of: ["10.0.0.4"]) == .offline)
        #expect(!MacNetworks(ranges: [.init(address: 0, mask: 0)]).holds("10.0.0.4"))
    }
}
