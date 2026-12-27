import Foundation
import MirrorDesk

/// Quick Settings: Android must really do what the sliders say, and tell its Wi-Fi. Android 17 answered to one volume
/// command and changed nothing. The old values come back.
extension ScreenCheck {
    @MainActor
    func quickSettings(_ window: MirrorWindowController) async throws {
        window.pressQuickSettings()
        try await wait("the phone's quick settings") { window.quickValues.volume != nil }
        let old = window.quickValues
        guard let volume = old.volume, let brightness = old.brightness else { throw CheckFailure("the phone knows no volume or no brightness") }
        guard old.wifi != nil else { throw CheckFailure("the phone does not tell whether Wi-Fi is on") }
        let (oldVolume, oldBrightness) = (try await phoneVolume(), try await shell("cmd", "display", "get-brightness", "--id", "0"))
        func putBack() async {
            _ = try? await shell("cmd", "audio", "set-volume", "3", "\(oldVolume)")
            _ = try? await shell("cmd", "display", "set-brightness", oldBrightness.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        do {
            // Many places in a row, as a hand sends them.
            let target = volume > 50 ? volume - 24 : volume + 24
            for step in 1...12 {
                window.setQuick(volume: volume + (target - volume) * Double(step) / 12, brightness: brightness > 50 ? brightness - Double(step) : brightness + Double(step))
                try await Task.sleep(for: .milliseconds(30))
            }
            try await Task.sleep(for: .seconds(2))
            let now = window.quickValues
            guard try await phoneVolume() != oldVolume, let new = now.volume, abs(new - target) <= 5 else {
                throw CheckFailure("the volume is \(now.volume ?? -1)% after a drag to \(target)%")
            }
            guard let light = now.brightness, abs(abs(light - brightness) - 12) <= 2 else {
                throw CheckFailure("the brightness went from \(brightness)% to \(now.brightness ?? -1)%, expected 12 more or less")
            }
        } catch {
            await putBack()
            throw error
        }
        await putBack()
        guard try await phoneVolume() == oldVolume else { throw CheckFailure("the volume did not come back") }
        window.pressQuickSettings()
        print("ok: Quick Settings knows Wi-Fi, and the phone follows both sliders")
    }

    /// From "AudioManager.getStreamVolume(3) -> 8".
    private func phoneVolume() async throws -> Int {
        let answer = try await shell("cmd", "audio", "get-stream-volume", "3")
        guard let value = answer.split(separator: ">").last.flatMap({ Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }) else {
            throw CheckFailure("Android does not tell its volume")
        }
        return value
    }
}
