import Foundation
import MirrorLink

/// What the window shows while there is no live picture: one title, one sentence, at most one main button.
/// PLAN.md 7.2 has the table. The wallpaper means "working on it", clear glass means "waiting for something".
struct ConnectScreen: Equatable, Sendable {
    /// `picture`: the last one of the session, blurred.
    enum Background: Equatable, Sendable { case wallpaper, glass, picture }

    enum Action: Equatable, Sendable {
        case tryAgain, pair, resume, copyDetails, allowLocalNetwork
        case help(Help)

        var label: String {
            switch self {
            case .tryAgain: "Try Again"
            case .pair: "Pair This Phone"
            case .resume: "Resume"
            case .copyDetails: "Copy Details"
            case .allowLocalNetwork: "Open Settings"
            case .help(.charging): "Show Me How"
            case .help(.networks): "How to Fix"
            case .help(.blocked): "Use Cable or Hotspot"
            }
        }
    }

    enum Help: Equatable, Sendable { case charging, networks, blocked }

    /// One line of the set-up.
    struct Tick: Equatable, Sendable {
        enum State: Equatable, Sendable { case waiting, working, done }
        let label: String
        let state: State
    }

    var background = Background.glass
    var symbol: String?
    var title: String
    var text = ""
    var action: Action?
    var secondAction: Action?
    var ticks: [Tick] = []
    /// Only while it connects: the phone's name, large, and how full it is. 0 to 1.
    var name: String?
    var progress = 0.0

    /// Title and text in one, for VoiceOver.
    var spoken: String { [title + (name.map { " " + $0 } ?? ""), text].filter { !$0.isEmpty }.joined(separator: ". ") }

    static let quiet = Duration.seconds(1)
    static let detailAfter = Duration.seconds(4)
    static let reasonAfter = Duration.seconds(10)
    /// Times after which the same facts give another screen.
    static let steps = [quiet, detailAfter, reasonAfter]

    /// Nil: only the picture.
    init?(_ facts: ConnectFacts, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) {
        if let problem = facts.problem {
            self = .broken(problem)
        } else if let setUp = facts.setUp {
            self = .settingUp(setUp, facts)
        } else if facts.isPaused {
            self.init(symbol: "pause.circle", title: "Paused", text: "Mirror stopped while this Mac was locked.", action: .resume)
        } else if facts.session == .live {
            return nil
        } else if facts.session == .broken, facts.waited < Self.quiet {
            // The last picture blurs. Most breaks are over before anybody could read a text.
            return nil
        } else if facts.phone == nil {
            self = .firstPhone(facts)
        } else {
            self = .paired(facts, name: facts.phone ?? "", Clock(now: now, calendar: calendar, locale: locale))
        }
    }

    private init(
        background: Background = .glass, symbol: String? = nil, title: String, text: String = "", action: Action? = nil,
        secondAction: Action? = nil, ticks: [Tick] = [], name: String? = nil, progress: Double = 0
    ) {
        (self.background, self.symbol, self.title, self.text) = (background, symbol, title, text)
        (self.action, self.secondAction, self.ticks) = (action, secondAction, ticks)
        (self.name, self.progress) = (name, progress)
    }

    // MARK: - Without a phone

    private static func firstPhone(_ facts: ConnectFacts) -> ConnectScreen {
        if let cable = cable(facts.cable) { return cable }
        guard facts.cable == .ready else {
            return ConnectScreen(symbol: "cable.connector", title: "Connect your phone",
                                 text: "Use a USB cable. After the set-up Mirror also works without it.")
        }
        // By itself, pairing starts at once, and this is never read.
        return facts.pairsByItself ? settingUp(.step(.installing), facts)
            : ConnectScreen(symbol: "smartphone", title: "Pair this phone?", text: "Mirror forgot this phone. Pair it to use it again.", action: .pair)
    }

    private static func settingUp(_ setUp: ConnectFacts.SetUp, _ facts: ConnectFacts) -> ConnectScreen {
        if case .failed(let reason) = setUp {
            // What stops it is often still visible on the cable, in clearer words.
            return cable(facts.cable) ?? ConnectScreen(
                symbol: "exclamationmark.triangle", title: "The set-up did not finish", text: reason, action: .tryAgain, secondAction: .copyDetails)
        }
        let done = switch setUp {
        case .step(.installing), .failed: 0
        case .step(.pairing): 1
        case .pictures: 2
        case .done: 3
        }
        let labels = ["Install Mirror on the phone", "Pair it with this Mac", "Get the first picture"]
        let ticks = labels.enumerated().map { Tick(label: $1, state: $0 < done ? .done : $0 == done ? .working : .waiting) }
        return setUp == .done
            ? ConnectScreen(symbol: "checkmark.circle", title: "Ready", text: "You can unplug the cable.", ticks: ticks)
            : ConnectScreen(symbol: "smartphone", title: "Setting up your phone", text: "Leave the cable in.", ticks: ticks)
    }

    /// What only the user can do, at the cable. Nil when there is nothing to do.
    private static func cable(_ cable: ConnectFacts.Cable) -> ConnectScreen? {
        switch cable {
        case .none, .ready: nil
        case .chargingOnly:
            ConnectScreen(symbol: "bolt.fill", title: "The phone is only charging",
                          text: "Turn on USB debugging on the phone. If it is on, try another cable: some only charge.", action: .help(.charging))
        case .notAllowed:
            ConnectScreen(symbol: "hand.tap", title: "Tap Allow on your phone",
                          text: "Unlock it. It asks whether this Mac may use it. Tick \"Always allow from this computer\".")
        case .neverUnlocked:
            ConnectScreen(symbol: "lock.open", title: "Unlock your phone once", text: "After a restart Mirror cannot run on it before that.")
        case .tooOld:
            ConnectScreen(symbol: "exclamationmark.triangle", title: "This Android is too old",
                          text: "Mirror needs Android 14 or newer. Look for an update in the phone's Settings, under System.")
        case .lost:
            ConnectScreen(symbol: "cable.connector.slash", title: "Plug the cable in again",
                          text: "The phone is on the cable, but it does not answer this Mac. Unplug it and connect it again.")
        case .several:
            ConnectScreen(symbol: "smartphone", title: "Two phones are connected", text: "Unplug the one that you do not want to use.")
        }
    }

    // MARK: - With a phone

    private static func paired(_ facts: ConnectFacts, name: String, _ clock: Clock) -> ConnectScreen {
        if let failure = facts.failure, !facts.isReachable, failure.needsPairing(in: facts.network) {
            let isHere = facts.cable == .ready
            return ConnectScreen(
                symbol: "link", title: "Pair again", text: "\(name) and this Mac do not know each other any more."
                    + (isHere ? "" : " Connect the cable first."), action: isHere ? .pair : nil)
        }
        if !facts.isReachable, let cable = cable(facts.cable) { return cable }
        if facts.failures >= ConnectFacts.mostFailures {
            return .broken("\(name) answered, but sent no picture. Unlock it and try again. If that does not help, restart it.")
        }
        // The first look is not over, or there is a way to the phone.
        let isTrying = facts.isReachable || facts.isSearching || facts.failure == nil || facts.session == .starting || facts.session == .opened
        guard !isTrying || (facts.waited >= reasonAfter && !facts.isReachable) else { return connecting(facts, name) }
        let missing = missing(facts, name, clock)
        guard isTrying else { return missing }
        // Still at it, but the user has waited long enough to be told why.
        var screen = connecting(facts, name)
        screen.text = facts.failure == nil ? screen.text : missing.title + ". " + missing.text
        screen.action = .tryAgain
        return screen
    }

    private static func connecting(_ facts: ConnectFacts, _ name: String) -> ConnectScreen {
        let isBack = facts.session == .broken
        let progress = switch facts.session {
        case .live: 1.0
        case .opened: 0.8
        case .starting: 0.5
        case .none, .broken: facts.isReachable ? 0.4 : 0
        }
        let detail = facts.waited < detailAfter ? "" : facts.isReachable ? "Waiting for the picture"
            : facts.cable == .ready ? "Starting Mirror on the phone" : "Looking on Wi-Fi"
        var screen = ConnectScreen(background: isBack ? .picture : .wallpaper, title: isBack ? "Reconnecting to" : "Connecting to", text: detail, name: name, progress: progress)
        if facts.waited >= reasonAfter { screen.action = .tryAgain }
        return screen
    }

    /// The search is over and found nothing. The reason that fits best comes first.
    private static func missing(_ facts: ConnectFacts, _ name: String, _ clock: Clock) -> ConnectScreen {
        let plugIn = ConnectScreen(symbol: "cable.connector", title: "Plug in once",
                                   text: "\(name) was restarted, or Mirror stopped on it. The cable starts it again.")
        switch facts.failure {
        case .localNetworkDenied:
            return ConnectScreen(symbol: "network.slash", title: "macOS blocks Mirror",
                                 text: "Allow Mirror under Privacy & Security, Local Network.", action: .allowLocalNetwork)
        case .refused, .versionMismatch:
            // It is there and answers, but not our program, or an old one.
            return plugIn
        case .helper(let failure):
            return .broken(Advice(LinkFailure.helper(failure)).text)
        default: break
        }
        switch facts.network {
        case .offline:
            return ConnectScreen(symbol: "wifi.slash", title: "This Mac is offline", text: "Turn Wi-Fi on, or connect the cable.", action: .tryAgain)
        case .other:
            return ConnectScreen(symbol: "wifi.exclamationmark", title: "Different Wi-Fi",
                                 text: "\(name) was last seen in another network than this Mac is in now. Join the same one with both.", action: .help(.networks), secondAction: .tryAgain)
        case .same where facts.wasInThisNetwork:
            return ConnectScreen(symbol: "wifi.exclamationmark", title: "This Wi-Fi blocks the connection",
                                 text: "\(name) is in the same Wi-Fi, but this network keeps devices apart. Use the cable or the phone's hotspot.", action: .help(.blocked), secondAction: .tryAgain)
        case .same, .unknown:
            return ConnectScreen(symbol: "antenna.radiowaves.left.and.right.slash", title: "\(name) is not nearby",
                                 text: (facts.lastSeen.map { "Last seen \(clock.text($0)). " } ?? "") + "Bring it into this Wi-Fi, or connect the cable.", action: .tryAgain)
        }
    }

    private static func broken(_ reason: String) -> ConnectScreen {
        ConnectScreen(symbol: "exclamationmark.triangle", title: "Something went wrong", text: reason, action: .tryAgain, secondAction: .copyDetails)
    }

    /// "20:47" today, "yesterday, 20:47", or the date.
    private struct Clock {
        let now: Date
        let calendar: Calendar
        let locale: Locale

        func text(_ date: Date) -> String {
            var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            let time = date.formatted(style)
            if calendar.isDate(date, inSameDayAs: now) { return time }
            if let day = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: day) { return "yesterday, \(time)" }
            style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            return date.formatted(style)
        }
    }
}

extension LinkFailure {
    /// One side does not have the other one's certificate any more.
    func needsPairing(in network: ConnectFacts.Network) -> Bool {
        switch self {
        // In another network it is more likely a stranger's phone at the address that ours had.
        case .wrongPhoneCertificate: network == .same
        case .macCertificateRefused, .badMacIdentity, .notPaired, .helper(.otherCertificate), .helper(.unpaired): true
        default: false
        }
    }
}
