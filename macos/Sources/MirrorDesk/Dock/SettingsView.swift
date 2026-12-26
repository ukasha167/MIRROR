import AppKit
import MirrorRenderer
import SwiftUI

/// The Dock app's settings. Each control writes to the user defaults, and the phone's window reads them there.
struct SettingsView: View {
    @AppStorage(ScrollSettings.directionKey) private var direction = ScrollSettings.Direction.mac
    @AppStorage(ScrollSettings.speedKey) private var speed = 1.0

    var body: some View {
        Form {
            Section {
                Picker("Direction", selection: $direction) {
                    ForEach(ScrollSettings.Direction.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Slider(value: $speed, in: ScrollSettings.speeds, step: 0.25) {
                    Text("Speed")
                } minimumValueLabel: {
                    Text("Slow")
                } maximumValueLabel: {
                    Text("Fast")
                }
                LabeledContent("Compared with this Mac", value: speed.formatted(.percent))
            } header: {
                Text("Scrolling")
            } footer: {
                Text("For apps on the phone, with the trackpad and the mouse wheel. Home, the App Switcher and the swipe back always follow your fingers.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    @MainActor static func window() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
        window.title = "Mirror Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

private extension ScrollSettings.Direction {
    var title: String {
        switch self {
        case .mac: "Same as this Mac"
        case .natural: "Content follows the fingers"
        case .reversed: "Content goes the other way"
        }
    }
}
