import Foundation
import MirrorLink

/// Holds the phone's quick settings state for the panel over its picture.
@MainActor
final class QuickSettingsModel: ObservableObject {
    @Published private(set) var isOpen = false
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

    var onRefresh: () -> Void = {}
    var onSet: (QuickControl, UInt8) -> Void = { _, _ in }
    var onOpenChanged: (Bool) -> Void = { _ in }

    var hasData: Bool {
        wifi != nil || bluetooth != nil || doNotDisturb != nil || flashlight != nil || brightness != nil || volume != nil
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        isLoading = !hasData && !isUnsupported
        onOpenChanged(true)
        onRefresh()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        onOpenChanged(false)
    }

    func toggleOpen() {
        if isOpen { close() } else { open() }
    }

    func reset() {
        let wasOpen = isOpen
        isOpen = false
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
        wifi = Self.flag(state.wifi)
        bluetooth = Self.flag(state.bluetooth)
        doNotDisturb = Self.flag(state.doNotDisturb)
        flashlight = Self.flag(state.flashlight)
        brightness = Self.percent(state.brightness)
        volume = Self.percent(state.volume)
        isLoading = false
        isUnsupported = false
    }

    func toggle(_ control: QuickControl) {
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
        if old?.rounded() != clamped.rounded() { onSet(control, UInt8(clamped.rounded())) }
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
