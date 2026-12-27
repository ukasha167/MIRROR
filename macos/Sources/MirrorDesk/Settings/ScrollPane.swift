import MirrorRenderer
import SwiftUI

struct ScrollPane: View {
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
                SettingsNote("For apps on the phone, with the trackpad and the mouse wheel. Home, the App Switcher and the swipe back always follow your fingers.")
            }
        }
        .settingsPane()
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
