import Foundation
import MirrorLink

/// Holds the phone's quick settings state for the panel over its picture.
@MainActor
final class QuickSettingsModel: ObservableObject {
    @Published private(set) var isOpen = false
    /// How much of it will be there: a hand may hold it halfway. Not published: the pieces look the same at each share.
    var share: CGFloat = 0
    @Published private(set) var isLoading = false
    @Published private(set) var isUnsupported = false

    @Published private(set) var wifi: Bool?
    @Published private(set) var bluetooth: Bool?
    @Published private(set) var doNotDisturb: Bool?
    @Published private(set) var flashlight: Bool?
    @Published private(set) var brightness: Double?
    @Published private(set) var volume: Double?
    @Published var nowPlaying: NowPlayingItem?
    var onMedia: (MediaAction) -> Void = { _ in }

    /// For the line with the battery.
    @Published var status: PhoneStatus?
    /// Opens the phone's own settings.
    var onSettings: () -> Void = {}

    var onRefresh: () -> Void = {}
    var onSet: (QuickControl, UInt8) -> Void = { _, _ in }
    var onOpenChanged: (Bool) -> Void = { _ in }

    /// The phone uses Wi-Fi for Mirror, so the user should know what follows. Calls back when it may go on.
    var askAboutWifi: (@escaping () -> Void) -> Void = { $0() }
    /// Tests replace it. In seconds.
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    /// The slider under the hand, and until when the phone may still tell the state before a change.
    private var held: Set<QuickControl> = []
    private var settles: [QuickControl: TimeInterval] = [:]
    private var check: DispatchWorkItem?

    var hasData: Bool {
        wifi != nil || bluetooth != nil || doNotDisturb != nil || flashlight != nil || brightness != nil || volume != nil
    }

    func name(of state: Bool?) -> String {
        state.map { $0 ? words("On") : words("Off") } ?? (isLoading ? " " : words("Unavailable"))
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        share = 1
        isLoading = !hasData && !isUnsupported
        onOpenChanged(true)
        onRefresh()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        share = 0
        held = []
        onOpenChanged(false)
    }

    func toggleOpen() {
        if isOpen { close() } else { open() }
    }

    func reset() {
        let wasOpen = isOpen
        isOpen = false
        share = 0
        (held, settles) = ([], [:])
        check?.cancel()
        isLoading = false
        isUnsupported = false
        wifi = nil
        bluetooth = nil
        doNotDisturb = nil
        flashlight = nil
        brightness = nil
        volume = nil
        if wasOpen { onOpenChanged(false) }
    }

    func markUnsupported() {
        isUnsupported = true
        isLoading = false
    }

    func apply(_ state: QuickSettingsState) {
        if isNews(.wifi) { wifi = Self.flag(state.wifi) }
        if isNews(.bluetooth) { bluetooth = Self.flag(state.bluetooth) }
        if isNews(.doNotDisturb) { doNotDisturb = Self.flag(state.doNotDisturb) }
        if isNews(.flashlight) { flashlight = Self.flag(state.flashlight) }
        if isNews(.brightness) { brightness = Self.percent(state.brightness) }
        if isNews(.volume) { volume = Self.percent(state.volume) }
        isLoading = false
        isUnsupported = false
    }

    private func isNews(_ control: QuickControl) -> Bool { !held.contains(control) && (settles[control] ?? 0) <= now() }

    /// The phone needs a moment, and what it reads until then is old. After that its word counts, also when it refused.
    private func changed(_ control: QuickControl) {
        let time: TimeInterval = control == .wifi || control == .bluetooth ? 3 : 0.8
        settles[control] = now() + time
        check?.cancel()
        let check = DispatchWorkItem { [weak self] in
            guard let self, isOpen, held.isEmpty else { return }
            onRefresh()
        }
        self.check = check
        let last = (settles.values.max() ?? 0) - now()
        DispatchQueue.main.asyncAfter(deadline: .now() + last + 0.05, execute: check)
    }

    /// A hand on a slider.
    func hold(_ control: QuickControl, _ isHeld: Bool) {
        if isHeld {
            held.insert(control)
        } else if held.remove(control) != nil {
            changed(control)
        }
    }

    func toggle(_ control: QuickControl) {
        guard control == .wifi, wifi == true else { return flip(control) }
        askAboutWifi { [weak self] in if self?.wifi == true { self?.flip(.wifi) } }
    }

    private func flip(_ control: QuickControl) {
        let current: Bool? = switch control {
        case .wifi: wifi
        case .bluetooth: bluetooth
        case .doNotDisturb: doNotDisturb
        case .flashlight: flashlight
        case .brightness, .volume: nil
        }
        guard let current else { return }
        let next = !current
        switch control {
        case .wifi: wifi = next
        case .bluetooth: bluetooth = next
        case .doNotDisturb: doNotDisturb = next
        case .flashlight: flashlight = next
        case .brightness, .volume: return
        }
        changed(control)
        onSet(control, next ? 1 : 0)
    }

    func setSlider(_ control: QuickControl, to percent: Double) {
        let clamped = min(max(percent, 0), 100)
        // A drag tells more places than the phone has steps.
        let old = control == .brightness ? brightness : volume
        switch control {
        case .brightness: brightness = clamped
        case .volume: volume = clamped
        case .wifi, .bluetooth, .doNotDisturb, .flashlight: return
        }
        guard old?.rounded() != clamped.rounded() else { return }
        changed(control)
        onSet(control, UInt8(clamped.rounded()))
    }

    private static func flag(_ raw: UInt8) -> Bool? {
        switch raw {
        case 0: false
        case 1: true
        default: nil
        }
    }

    private static func percent(_ raw: UInt8) -> Double? {
        raw <= 100 ? Double(raw) : nil
    }
}
