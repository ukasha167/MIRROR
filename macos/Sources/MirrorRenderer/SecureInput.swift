import Carbon.HIToolbox

/// macOS's secure keyboard entry, as every password field on the Mac turns it on: no other program can read the keys.
/// macOS counts the calls of each program, so each "on" needs exactly one "off".
@MainActor
package final class SecureInput {
    package private(set) var isOn = false
    /// Tests replace it, since the real one changes the whole Mac.
    package var apply: @MainActor (Bool) -> Bool = { ($0 ? EnableSecureEventInput() : DisableSecureEventInput()) == noErr }

    func set(_ wanted: Bool) {
        guard wanted != isOn, apply(wanted) else { return }
        isOn = wanted
    }

    isolated deinit { set(false) }
}
