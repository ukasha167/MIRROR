import Foundation
import MirrorLink

/// Gathers what is known about the way to the phone, and says what the window shows while there is no
/// picture. It pairs the first phone by itself. It starts no session: the window does that when the link
/// answers.
@MainActor
final class PhoneConnector {
    /// The present screen, after each change. Nil: only the picture.
    var onScreen: (ConnectScreen?) -> Void = { _ in }
    /// The phone's looks changed. Nil after the phone was forgotten.
    var onLook: (PhoneLook?) -> Void = { _ in }
    private(set) var screen: ConnectScreen?
    private(set) var look: PhoneLook?

    /// All changes go through `change`.
    private(set) var facts = ConnectFacts()

    let adb: any AdbBridge
    let clock: any LinkClock
    let addresses: any SavedPhoneStore
    private let looks: SavedLook
    private let findNetworks: @Sendable () -> MacNetworks
    var link: LinkService?
    private var paired: PairedPhone?
    private var watchers: [Task<Void, Never>] = []

    // The cable (see PhoneConnector+Cable.swift).
    var charging = false
    /// The phone on the cable that adb can use.
    var serial: String?
    var model: String?
    var unlockCheck: Task<Void, Never>?
    private var hasFreshLook = false
    /// When the cable last showed that the phone is in this Mac's network.
    private var sameNetworkAt: Duration?

    /// The user began to wait at this time.
    private var waitsSince: Duration
    private var alarm: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var retries = 0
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

    init(adb: any AdbBridge, looks: SavedLook = .standard, addresses: any SavedPhoneStore = UserDefaultsPhoneStore(),
         clock: any LinkClock = SystemLinkClock(), networks: @escaping @Sendable () -> MacNetworks = { .current() }) {
        (self.adb, self.looks, self.addresses, self.clock, findNetworks) = (adb, looks, addresses, clock, networks)
        waitsSince = clock.now
        look = looks.load()
        screen = ConnectScreen(facts)
    }

    /// Watches the cable and the searches of `link`.
    func start(_ link: LinkService) {
        self.link = link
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
        for task in watchers + [alarm, retry, ending, unlockCheck].compactMap({ $0 }) { task.cancel() }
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

    private func waitFromNow() { waitsSince = clock.now }

    // MARK: - What happens

    /// The link has another state, or learned something about the phone.
    func linkChanged(to state: LinkState, _ phone: PairedPhone?) {
        paired = phone
        let isReachable = switch state {
        case .ready, .live, .weak: true
        case .notSetUp, .away, .nearby, .reconnecting: false
        }
        change {
            $0.phone = phone?.model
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
            if !isSearching, let failure, $0.setUp == .pictures { $0.setUp = .failed(Self.words(failure)) }
            $0.network = network
            $0.wasInThisNetwork = isFresh && network == .same
        }
        if !isSearching, failure != nil { retryLater() }
    }

    func sessionChanged(_ session: ConnectFacts.Session) {
        let old = facts.session
        guard session != old else { return }
        // A broken session that ends goes on being the same wait.
        if old == .live { waitFromNow() }
        change {
            $0.session = session
            if session == .live { $0.failures = 0 }
            if session == .none, old == .starting || old == .opened { $0.failures += 1 }
            if $0.setUp == .pictures, $0.failures >= ConnectFacts.mostFailures {
                $0.setUp = .failed("The phone is paired, but it sent no picture.")
            }
        }
        if session == .live, facts.setUp == .pictures { finishSetUp() }
    }

    /// The Mac's screen was locked, or unlocked.
    func pause(_ isPaused: Bool) {
        if !isPaused { waitFromNow() }
        change { $0.isPaused = isPaused }
    }

    func report(problem: String?) { change { $0.problem = problem } }

    // MARK: - Searching again

    private func watchedChanged() {
        if isWatched { tryAgain() } else { stopRetrying() }
    }

    /// The user wants the phone now.
    func tryAgain() {
        waitFromNow()
        stopRetrying()
        change {
            $0.failures = 0
            if case .failed = $0.setUp { $0.setUp = nil }
        }
        pairFirstPhone()
        guard facts.phone != nil, !facts.isReachable, let link else { return }
        Task { await link.link.searchNow() }
    }

    private func stopRetrying() {
        retry?.cancel()
        retry = nil
        retries = 0
    }

    private func retryLater() {
        retry?.cancel()
        // A broken session searches by itself, without a pause.
        guard isWatched, facts.phone != nil, !facts.isReachable, facts.session != .broken, !facts.isPaused, let link else { return }
        let end = clock.now + Self.retryPauses[min(retries, Self.retryPauses.count - 1)]
        retries += 1
        retry = Task { [clock] in
            do { try await clock.sleep(until: end) } catch { return }
            await link.link.searchNow()
        }
    }

    // MARK: - Set-up

    /// Without a paired phone, the one on the cable gets paired. Not one that the user has just forgotten.
    func pairFirstPhone() {
        guard facts.phone == nil, facts.pairsByItself, facts.setUp == nil else { return }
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
                    Task { @MainActor [weak self] in self?.reached(step) }
                }
                waitFromNow()
                hasFreshLook = false
                change {
                    $0.pairsByItself = true
                    $0.failure = nil
                    $0.setUp = $0.session == .live ? .done : .pictures
                }
                if facts.setUp == .done { finishSetUp() }
                if facts.isReachable { readLook() }
            } catch {
                change { $0.setUp = .failed(Self.words(error)) }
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

    private static func words(_ error: any Error) -> String {
        guard let error = error as? any LocalizedError else { return error.localizedDescription }
        return [error.errorDescription, error.recoverySuggestion].compactMap { $0 }.joined(separator: " ")
    }

    /// Deletes the phone from this Mac, and Mirror's program from the phone when it is on the cable. Throws
    /// when only the second part failed.
    func forget() async throws {
        let onCable = serial != nil && serial == paired?.serial ? serial : nil
        ending?.cancel()
        looks.forget()
        addresses.forgetAddress()
        look = nil
        sameNetworkAt = nil
        change {
            $0.pairsByItself = $0.cable == .none
            $0.setUp = nil
            $0.failures = 0
            $0.failure = nil
        }
        onLook(nil)
        try await link?.forget(serial: onCable)
    }

    // MARK: - Looks

    /// Once for each time the cable is plugged in. The phone must be the paired one, with our program on it.
    private func readLook() {
        guard !hasFreshLook, let link, let serial, serial == paired?.serial, facts.cable == .ready else { return }
        hasFreshLook = true
        Task {
            // Nothing depends on it. The next cable tries again.
            guard let new = try? await link.look(serial: serial), facts.phone != nil, new != look else { return }
            look = new
            try? looks.save(new)
            onLook(new)
        }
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
        if cable == .ready { pairFirstPhone() }
    }
}
