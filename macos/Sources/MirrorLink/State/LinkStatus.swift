import Foundation

/// What the user sees of the link. PLAN section 6.2 describes each one.
public enum LinkState: Equatable, Sendable {
    /// No paired phone.
    case notSetUp
    /// Paired and not reachable.
    case away
    /// The Android app answers, the helper does not. That app has no link yet, so nothing sends
    /// `appLinkUp` and this state is never entered.
    case nearby
    /// The helper answers. A window opens at once.
    case ready
    /// A session runs.
    case live
    /// A session runs on a bad network.
    case weak
    /// The phone went silent during a session. The last picture stays.
    case reconnecting
}

enum LinkEvent: Equatable, Sendable {
    case paired
    case forgotten
    case appLinkUp
    case appLinkDown
    /// A phone on the cable, or another network.
    case pathsChanged
    case helperFound
    /// The connection without a session closed.
    case helperLost
    case searchFailed
    case sessionOpened
    /// The last session ended.
    case sessionsEnded
    /// The worst one of all sessions.
    case health(LinkHealth)
    /// The lowest bit rate is still too much.
    case starved(Bool)
    /// `reconnecting` took longer than the phone keeps a display.
    case gaveUp
}

enum LinkEffect: Equatable, Sendable {
    enum Scope: Equatable, Sendable {
        case everywhere
        /// Only what is better than the network in use.
        case cable
    }

    case search(Scope)
    case searchAgainSoon
    case stopSearch
    /// Send `gaveUp` when the state is still `reconnecting` after the limit.
    case giveUpLater
    case dropIdleConnection
    case endSessions
    case forgetEverything
}

/// The state of the link with what it needs to decide the next one. It has no clock and does
/// nothing itself: `PhoneLink` carries out the effects.
struct LinkStatus: Equatable, Sendable {
    private(set) var state = LinkState.notSetUp
    private var hasHelper = false
    private var hasApp = false
    private var isStarved = false
    private var health = LinkHealth.good

    func after(_ event: LinkEvent) -> (LinkStatus, [LinkEffect]) {
        var next = self
        let effects = next.take(event)
        return (next, effects)
    }

    private var withoutHelper: LinkState { hasApp ? .nearby : .away }

    private mutating func take(_ event: LinkEvent) -> [LinkEffect] {
        switch (state, event) {
        case (_, .paired):
            self = LinkStatus()
            state = .away
            return [.search(.everywhere)]
        case (.notSetUp, _):
            return []
        case (_, .forgotten):
            self = LinkStatus()
            return [.forgetEverything]

        case (_, .appLinkUp), (_, .appLinkDown):
            hasApp = event == .appLinkUp
            if state == .away || state == .nearby { state = withoutHelper }
            return []

        case (.live, .pathsChanged):
            return [.search(.cable)]
        case (.ready, .pathsChanged):
            return [.search(hasHelper ? .cable : .everywhere)]
        case (_, .pathsChanged):
            return [.search(.everywhere)]

        case (_, .helperFound):
            hasHelper = true
            if state == .away || state == .nearby { state = .ready }
            return []
        case (_, .helperLost):
            hasHelper = false
            // Stay ready while the search runs. A pulled cable with Wi-Fi in reach takes a moment.
            return state == .ready ? [.search(.everywhere)] : []
        case (.reconnecting, .searchFailed):
            return [.searchAgainSoon]
        case (.ready, .searchFailed) where !hasHelper:
            state = withoutHelper
            return []
        case (_, .searchFailed):
            return []

        case (_, .sessionOpened):
            state = .live
            health = .good
            isStarved = false
            return []
        case (.live, .sessionsEnded), (.weak, .sessionsEnded):
            state = .ready
            return hasHelper ? [] : [.search(.everywhere)]
        case (.reconnecting, .sessionsEnded):
            state = hasHelper ? .ready : withoutHelper
            return []
        case (_, .sessionsEnded):
            return []

        case (_, .health(let new)):
            health = new
            return showHealth()
        case (_, .starved(let new)):
            isStarved = new
            return showHealth()

        case (.reconnecting, .gaveUp):
            state = withoutHelper
            hasHelper = false
            return [.stopSearch, .endSessions]
        case (_, .gaveUp):
            return []
        }
    }

    private mutating func showHealth() -> [LinkEffect] {
        guard state == .live || state == .weak || state == .reconnecting else { return [] }
        let old = state
        switch health {
        case .lost: state = .reconnecting
        // Silence cannot get better by turning into a shorter one: wait for a sign of life.
        case .late: state = old == .reconnecting ? .reconnecting : .weak
        case .good: state = isStarved ? .weak : .live
        }
        guard (old == .reconnecting) != (state == .reconnecting) else { return [] }
        if state == .reconnecting {
            hasHelper = false
            return [.dropIdleConnection, .search(.everywhere), .giveUpLater]
        }
        // The old path came back by itself, or the session moved to a new one.
        return hasHelper ? [] : [.stopSearch]
    }
}
