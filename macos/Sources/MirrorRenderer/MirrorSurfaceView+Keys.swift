import AppKit
import MirrorLink

/// Keys without a text field: shortcuts, games, terminals. The phone has a keyboard for them that apps take for
/// a real one, so a key goes down and up with the Mac's. A helper that has none gets key codes and text instead.
extension MirrorSurfaceView {
    public func received(_ keyboard: HardKeyboard) { hardKeys.isReady = keyboard.ready }

    /// False: the phone's keyboard cannot type this.
    func pressHard(_ event: NSEvent) -> Bool {
        guard let reports = hardKeys.press(event) else { return false }
        reports.forEach { onText?(.keys($0)) }
        return true
    }

    func send(_ report: HardKeys?) {
        if let report { onText?(.keys(report)) }
    }
}
