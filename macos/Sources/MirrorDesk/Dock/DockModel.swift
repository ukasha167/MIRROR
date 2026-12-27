import Combine
import Foundation
import MirrorLink

/// What the settings and the menu bar panel show. It changes only when one of the values does.
@MainActor
final class DockModel: ObservableObject {
    struct Facts: Equatable {
        /// The name that the user reads. Nil: no phone is paired.
        var phone: String?
        /// The phone's own name for its model.
        var model: String?
        /// What the user called it.
        var ownName: String?
        var state = ""
        /// 0 to 100. Nil without a session: only that tells it.
        var battery: Int?
        var isCharging = false
        var canPair = false
        var canApproveNetwork = false
        var wifiNote: String?
        var syncsClipboard = true
        var keepsToolbar = false
        var quickShare = ""
        var transfer: String?
        /// The files that wait or move can be stopped from here.
        var canStop = false
        /// The newest first.
        var sessions: [SavedSession] = []
        /// The first of them still runs.
        var isInSession = false
        var nowPlaying: NowPlayingItem?
        var activeOTP: OTPEvent?
    }

    @Published private(set) var facts = Facts()
    weak var dock: DockController?
    private var outlets: [AnyCancellable] = []

    init(_ dock: DockController) {
        self.dock = dock
        // It says so before the change, so read it one turn later.
        dock.desk.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in
            MainActor.assumeIsolated { self?.update() }
        }.store(in: &outlets)
        update()
    }

    func update() {
        guard let dock else { return }
        let (desk, connector) = (dock.desk, dock.connector)
        // The last session's numbers are old.
        let status = dock.hasPicture ? dock.window?.phoneStatus : nil
        let new = Facts(
            phone: connector.facts.phone, model: connector.saved?.name, ownName: connector.saved?.ownName,
            state: Self.state(connector.facts, connector.screen, isWatched: connector.isWatched),
            battery: status.map { min(Int($0.battery), 100) }, isCharging: status?.charging ?? false,
            canPair: dock.canPair, canApproveNetwork: desk.canApproveNetwork, wifiNote: desk.wifiSetup,
            syncsClipboard: desk.clipboardEnabled, keepsToolbar: dock.keepsToolbar,
            quickShare: Self.quickShare(desk.quickShareLabel), transfer: desk.transferLabel, canStop: desk.isSending,
            sessions: connector.history.sessions, isInSession: connector.history.isRunning,
            nowPlaying: desk.continuity.preferences.nowPlayingEnabled ? desk.continuity.nowPlaying : nil,
            activeOTP: desk.continuity.preferences.otpHelperEnabled ? desk.continuity.activeOTP : nil)
        if new != facts { facts = new }
    }

    /// One short line. `isWatched`: the window is open, so its screen is up to date.
    static func state(_ facts: ConnectFacts, _ screen: ConnectScreen?, isWatched: Bool) -> String {
        guard facts.phone != nil else { return words("No phone is paired") }
        if facts.session == .live { return words("Connected") }
        // "Connecting to" goes on with the phone's name, which stands there already.
        if isWatched, let screen { return screen.name == nil ? screen.title : facts.session == .broken ? words("Reconnecting") : words("Connecting") }
        return facts.isReachable ? words("Connected") : facts.isSearching ? words("Looking for the phone") : words("Not nearby")
    }

    /// "Quick Share: visible as MacBook" next to the words "Quick Share".
    static func quickShare(_ label: String) -> String {
        let text = label.hasPrefix("Quick Share: ") ? String(label.dropFirst(13)) : label
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
