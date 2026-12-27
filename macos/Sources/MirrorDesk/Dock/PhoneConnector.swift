import Foundation
import MirrorLink

/// Gathers what is known about the way to the phone, and says what the window shows while there is no
/// picture. It pairs the first phone by itself. It starts no session: the window does that when the link
/// answers.
@MainActor
final class PhoneConnector {
    /// The present screen, after each change. Nil: only the picture.
    var onScreen: (ConnectScreen?) -> Void = { _ in }
    /// After each change of the facts.
    var onFacts: () -> Void = {}
    /// The phone's name, size or looks changed. Nil after the phone was forgotten.
    var onPhone: (SavedPhone?) -> Void = { _ in }
    /// The set-up let go of the phone, so a session may start now. The link was ready before that.
    var onPaired: () -> Void = {}
    private(set) var screen: ConnectScreen?
    private(set) var saved: SavedPhone?

    /// All changes go through `change`.
    private(set) var facts = ConnectFacts()

    private(set) var adb: (any AdbBridge)?
    let clock: any LinkClock
    /// The time of day, for the history.
    let today: () -> Date
    let authPolicy: () -> SessionAuthPolicy
    var isUnlocked = false
    var history: SessionHistory
    let addresses: any SavedPhoneStore
    private let looks: SavedLook
    private let findNetworks: @Sendable () -> MacNetworks
    var link: LinkService?
    private var paired: PairedPhone?
    /// The link has read the pairing. Before that, "no phone" may be wrong, and must not start a set-up.
    private var isPairingKnown = false
    private var watchers: [Task<Void, Never>] = []

    // The cable (see PhoneConnector+Cable.swift).
    var seen = UsbPhones.Seen()
    /// adb's list. Nil until the adb server has answered.
    var attached: [AttachedPhone]?
    var lostCheck: Task<Void, Never>?
    let resetUsb: @Sendable () async -> Bool
    var lastReset: Duration?
    /// The phone on the cable that adb can use.
    var serial: String?
    var model: String?
    var unlockCheck: Task<Void, Never>?
    private var hasFreshLook = false
    /// The link tells old news until it has forgotten the phone too.
    private var isForgetting = false
    /// When the cable last showed that the phone is in this Mac's network.
    private var sameNetworkAt: Duration?

    /// The user began to wait at this time.
    private var waitsSince: Duration
    private var alarm: Task<Void, Never>?
    // Searching again (see PhoneConnector+Search.swift).
    var retry: Task<Void, Never>?
    var retries = 0
    private var ending: Task<Void, Never>?

    /// The window is on screen. Without it nobody waits, and nothing searches again by itself.
    var isWatched = false { didSet { if isWatched != oldValue { watchedChanged() } } }

    /// The cable showed the phone's network this long ago at most, or it says nothing any more.
    private static let networkMemory = Duration.seconds(600)
    /// "You can unplug the cable" stays this long.
    nonisolated static let doneTime = Duration.seconds(3)
    /// Pauses between searches while the user looks at a phone that is not there. Nothing tells the Mac that
    /// a phone joined its Wi-Fi.
    nonisolated static let retryPauses: [Duration] = [.seconds(3), .seconds(5), .seconds(10), .seconds(20), .seconds(30)]

    /// Only the app itself passes `resetUsb` and `authPolicy`, so that no test touches a real cable or UserDefaults.
    init(looks: SavedLook = .standard, addresses: any SavedPhoneStore = UserDefaultsPhoneStore(),
         clock: any LinkClock = SystemLinkClock(), networks: @escaping @Sendable () -> MacNetworks = { .current() },
         today: @escaping () -> Date = { Date() }, authPolicy: @escaping () -> SessionAuthPolicy = { .whileUnlocked },
         resetUsb: @escaping @Sendable () async -> Bool = { false }) {
        (self.today, self.authPolicy, history) = (today, authPolicy, SessionHistory(folder: looks.folder))
        self.resetUsb = resetUsb
        (self.looks, self.addresses, self.clock, findNetworks) = (looks, addresses, clock, networks)
        waitsSince = clock.now
        saved = looks.load()
        facts.phone = saved?.title
        screen = ConnectScreen(facts)
    }

    /// Watches the cable and the searches of `link`.
    func start(_ link: LinkService, adb: any AdbBridge) {
        (self.link, self.adb) = (link, adb)
        watchers = [
            Task { [weak self] in await self?.watchCable() },
            Task { [weak self] in
                for await isSearching in link.link.searches {
                    let failure = await link.link.lastFailure
                    self?.searchChanged(isSearching, failure)
                }
            },
        ]
    }

    func stop() {
        note(.none)
        for task in watchers + [alarm, retry, ending, unlockCheck, lostCheck].compactMap({ $0 }) { task.cancel() }
    }

    // MARK: - Facts

    /// Changes the facts, works out the screen, and wakes up when time alone would change it.
    func change(_ edit: (inout ConnectFacts) -> Void) {
        edit(&facts)
        facts.waited = clock.now - waitsSince
        let next = ConnectScreen(facts)
        if next != screen {
            screen = next
            onScreen(next)
        }
        onFacts()
        setAlarm()
    }

    private func setAlarm() {
        alarm?.cancel()
        alarm = nil
        guard facts.session != .live, let step = ConnectScreen.steps.first(where: { $0 > facts.waited }) else { return }
        let time = waitsSince + step
        alarm = Task { [weak self, clock] in
            do { try await clock.sleep(until: time) } catch { return }
            self?.change { _ in }
        }
    }

    func waitFromNow() { waitsSince = clock.now }

    // MARK: - What happens

    /// The link has another state, or learned something about the phone.
    func linkChanged(to state: LinkState, _ phone: PairedPhone?) {
        guard !isForgetting else { return }
        (paired, isPairingKnown) = (phone, true)
        if let phone {
            let size = phone.screen.map { CGSize(width: $0.width, height: $0.height) }
            learn { ($0.name, $0.screen, $0.dpi) = (phone.model, size ?? $0.screen, phone.screen?.dpi ?? $0.dpi) }
        }
        let isReachable = switch state {
        case .ready, .live, .weak: true
        case .notSetUp, .away, .nearby, .reconnecting: false
        }
        change {
            $0.phone = phone.map { saved?.ownName ?? $0.model }
            $0.lastSeen = phone?.lastSeen
            $0.isReachable = isReachable
            if isReachable { $0.failure = nil }
        }
        if isReachable {
            stopRetrying()
            readLook()
        }
        pairFirstPhone()
    }

    private func searchChanged(_ isSearching: Bool, _ failure: LinkFailure?) {
        let known = (paired?.addresses ?? []) + [addresses.loadAddress()].compactMap { $0 }
        let network = isSearching ? facts.network : findNetworks().place(of: known)
        let isFresh = sameNetworkAt.map { clock.now - $0 < Self.networkMemory } ?? false
        change {
            $0.isSearching = isSearching
            if !isSearching { $0.failure = $0.isReachable ? nil : failure }
            if !isSearching, let failure, $0.setUp == .pictures { $0.setUp = .failed(Advice(failure).text) }
            $0.network = network
            $0.wasInThisNetwork = isFresh && network == .same
        }
        if !isSearching, failure != nil { retryLater() }
    }

    func sessionChanged(_ session: ConnectFacts.Session) {
        let old = facts.session
        guard session != old else { return }
        note(session)
        // A broken session that ends goes on being the same wait.
        if old == .live { waitFromNow() }
        change {
            $0.session = session
            if session == .live { $0.failures = 0 }
            if session == .none, old == .starting || old == .opened, !$0.isPaused { $0.failures += 1 }
            if $0.setUp == .pictures, $0.failures >= ConnectFacts.mostFailures {
                $0.setUp = .failed(words("The phone is paired, but it sent no picture. Unlock it and try again."))
            }
        }
        if session == .live, facts.setUp == .pictures { finishSetUp() }
    }

    /// A session may start now.
    var wantsSession: Bool {
        if case .step = facts.setUp { return false }
        return facts.isReachable && !facts.isPaused && !facts.needsUnlock && facts.failures < ConnectFacts.mostFailures
    }

    func report(problem: String?) { change { $0.problem = problem } }

    // MARK: - Set-up

    /// Without a paired phone, the one on the cable gets paired. Not one that the user has just forgotten.
    func pairFirstPhone() {
        guard isPairingKnown, facts.phone == nil, facts.pairsByItself, facts.setUp == nil else { return }
        pair()
    }

    /// Pairs the phone on the cable. Replaces an older pairing on both sides.
    func pair() {
        switch facts.setUp {
        case .step, .pictures: return
        case .done, .failed, nil: break
        }
        guard let link, let serial, facts.cable == .ready else { return }
        let model = self.model
        change { $0.setUp = .step(.installing) }
        Task {
            do {
                try await link.pair(serial: serial, model: model) { step in
                    Task { @MainActor in self.reached(step) }
                }
                waitFromNow()
                hasFreshLook = false
                isUnlocked = true
                change {
                    $0.pairsByItself = true
                    $0.failure = nil
                    $0.needsUnlock = false
                    $0.setUp = $0.session == .live ? .done : .pictures
                }
                if facts.setUp == .done { finishSetUp() }
                if facts.isReachable { readLook() }
                onPaired()
            } catch {
                change { $0.setUp = .failed(Advice(error).text) }
            }
        }
    }

    private func reached(_ step: PairingStep) {
        // These come through another task, so a late one must not undo the end.
        guard case .step = facts.setUp else { return }
        change { $0.setUp = .step(step) }
    }

    private func finishSetUp() {
        change { $0.setUp = .done }
        let end = clock.now + Self.doneTime
        ending = Task { [weak self, clock] in
            do { try await clock.sleep(until: end) } catch { return }
            self?.change { $0.setUp = nil }
        }
    }

    /// Deletes the phone from this Mac, and Mirror's program from the phone when it is on the cable. Throws
    /// when only the second part failed. `gone` runs once nothing here knows the phone any more, before the
    /// link takes its time: a session that ends then leads to no "Connecting to" and to no new session.
    func forget(gone: () -> Void = {}) async throws {
        let onCable = serial != nil && serial == paired?.serial ? serial : nil
        ending?.cancel()
        history.forget()
        looks.forget()
        addresses.forgetAddress()
        saved = nil
        sameNetworkAt = nil
        paired = nil
        isUnlocked = false
        isForgetting = true
        change {
            $0.phone = nil
            $0.isReachable = false
            $0.pairsByItself = $0.cable == .none
            $0.setUp = nil
            $0.needsUnlock = false
            $0.isUnlocking = false
            $0.unlockError = nil
            $0.failures = 0
            $0.failure = nil
        }
        onPhone(nil)
        gone()
        guard let link else { return isForgetting = false }
        do { try await link.forget(serial: onCable) } catch {
            await listenAgain(to: link)
            throw error
        }
        await listenAgain(to: link)
    }

    private func listenAgain(to link: LinkService) async {
        let (state, phone) = (await link.link.state, await link.link.phone)
        isForgetting = false
        linkChanged(to: state, phone)
    }

    // MARK: - Looks

    /// Once for each time the cable is plugged in. The phone must be the paired one, with our program on it.
    private func readLook() {
        guard !hasFreshLook, let link, let serial, serial == paired?.serial, facts.cable == .ready else { return }
        hasFreshLook = true
        Task {
            // Nothing depends on it. The next cable tries again.
            guard let new = try? await link.look(serial: serial), facts.phone != nil else { return }
            learn {
                if new.wallpaper != $0.look.wallpaper { $0.wallpaperNumber = nil }
                $0.look = new
            }
        }
    }

    /// Over the link, so also without a cable. Empty: a live wallpaper.
    func wallpaperCame(_ new: PhoneWallpaper) {
        guard new.changed, facts.phone != nil else { return }
        learn {
            $0.look.wallpaper = new.jpeg.isEmpty ? nil : new.jpeg
            $0.wallpaperNumber = new.number == 0 ? nil : new.number
        }
    }

    func learn(_ edit: (inout SavedPhone) -> Void) {
        var new = saved ?? SavedPhone()
        edit(&new)
        guard new != saved else { return }
        saved = new
        try? looks.save(new)
        onPhone(new)
    }

    // MARK: - From the cable

    func cableChanged(to cable: ConnectFacts.Cable) {
        let old = facts.cable
        guard cable != old else { return }
        if cable != .ready { hasFreshLook = false }
        if cable == .ready, let address = addresses.loadAddress(), findNetworks().holds(address) { sameNetworkAt = clock.now }
        change {
            $0.cable = cable
            if cable == .none { $0.pairsByItself = true }
            // The user did something about it, so an old failure says nothing any more.
            if case .failed = $0.setUp { $0.setUp = nil }
        }
        guard cable == .ready else { return }
        pairFirstPhone()
        if facts.isReachable { readLook() }
    }
}
