import Foundation
import MirrorLink

/// The new link beside adb. `setUpTools` calls `setUpLink` only when `MirrorLink.enabled` is on. Until
/// then `link` and `linkState` stay nil, and the rest does nothing.
extension DeskController {
    /// Starts the link for a phone that is paired already. Pairing itself waits for the menu.
    func setUpLink(adbPath: String) async {
        guard let server else { return }
        guard let helper = MirrorHelper.locate() else {
            linkNote = "New link: mirror-helper.jar is missing. Run make helper"
            onProblem("A part of Mirror is missing (mirror-helper.jar). Install Mirror again.")
            return
        }
        do {
            let files = try await helper.files(with: server)
            let bridge = AdbServer(adbPath: adbPath)
            let service = LinkService(adb: bridge, files: files, store: KeychainPairingStore(), addresses: UserDefaultsPhoneStore())
            onLink(service, bridge)
            await startLink(service)
        } catch {
            onProblem(error.localizedDescription)
            linkNote = "New link: \(error.localizedDescription)"
        }
    }

    func startLink(_ service: LinkService) async {
        link = service
        share.link = service.link
        linkState = .notSetUp
        linkWatcher = Task { [weak self] in
            for await state in service.link.states {
                let phone = await service.link.phone
                self?.linkChanged(to: state, phone: phone)
            }
        }
        do {
            try await service.link.start()
            // A phone that is not paired changes no state, but it has to be told too.
            let (state, phone) = (await service.link.state, await service.link.phone)
            linkChanged(to: state, phone: phone)
        } catch {
            linkNote = "New link: \(error.localizedDescription)"
            onProblem(error.localizedDescription)
        }
    }

    private func linkChanged(to state: LinkState, phone: PairedPhone?) {
        linkModel = phone?.model
        linkScreen = phone?.screen.map { CGSize(width: $0.width, height: $0.height) }
        if linkState != state { linkState = state }
        updateTarget()
        if !linkReaches { share.lost() }
        onLinkState(state, phone)
        if state == .ready { restartLostWindows() }
    }

    func restartLostWindows() {
        guard linkReaches else { return }
        windows.values.forEach { if $0.session.followsPhone { $0.restartIfLost() } }
    }

    /// True when a window can open over the link now.
    var linkReaches: Bool {
        switch linkState {
        case .ready, .live, .weak, .reconnecting: true
        case nil, .notSetUp, .away, .nearby: false
        }
    }

    /// True for a paired phone that the last search did not find.
    var linkIsAway: Bool { linkState == .away || linkState == .nearby }

    /// After a while without the phone the link stops searching. Call this when something happened
    /// that makes another try worth it.
    func searchIfAway() {
        guard linkIsAway, let link else { return }
        Task { await link.link.searchNow() }
    }

    /// A window's session ended. Whoever finds the phone first, the link or adb, brings it back.
    func windowLost() {
        restartLostWindows()
        searchIfAway()
        Task { await refresh() }
    }

    /// The phone's own screen has no virtual display, so it stays on adb. So does every window while
    /// only adb reaches the phone. When nothing does, the link's session searches for it.
    func linkSession(for kind: WindowKind) -> (any WindowSession)? {
        guard kind != .panelOff, linkReaches || (linkIsAway && phone == nil), let link else { return nil }
        return LinkWindowSession(link: link.link)
    }

    public func canOpen(_ kind: WindowKind) -> Bool { phone != nil || (kind != .panelOff && (linkReaches || linkIsAway)) }

    /// An open window can always be closed.
    func canToggle(_ kind: WindowKind) -> Bool { openWindows.contains(kind) || canOpen(kind) }

    // MARK: - Menu

    /// False hides everything about the link.
    public var showsLink: Bool { linkState != nil || linkNote != nil }

    /// Needs the cable. A running session would end, because the phone's helper starts again.
    public var canPair: Bool {
        guard link != nil, phone?.transport == .usb, !isPairing else { return false }
        return linkState == .notSetUp || linkState == .away || linkState == .ready
    }

    /// Only the menu calls this.
    public func pairPhone() {
        guard canPair, let link, let phone else { return }
        isPairing = true
        linkNote = "New link: pairing..."
        Task {
            do {
                try await link.pair(serial: phone.serial, model: phone.model)
                linkNote = nil
            } catch {
                linkNote = "New link: \(error.localizedDescription)"
            }
            isPairing = false
        }
    }

    public var linkLabel: String {
        if let linkNote { return linkNote }
        return switch linkState {
        case nil: ""
        case .notSetUp: "New link: connect the cable and pair the phone"
        case .away, .nearby: "New link: the phone's helper is not reachable. Connect the cable once"
        case .ready: "New link: ready"
        case .live: "New link: connected"
        case .weak: "New link: weak signal"
        case .reconnecting: "New link: reconnecting"
        }
    }
}
