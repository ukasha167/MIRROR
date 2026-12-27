import MirrorRenderer
import SwiftUI

struct ScrollPane: View {
    @AppStorage(ScrollSettings.directionKey) private var direction = ScrollSettings.Direction.mac
    @AppStorage(ScrollSettings.speedKey) private var speed = 1.0

    var body: some View {
        Form {
            Section {
                Picker(words("Direction"), selection: $direction) {
                    ForEach(ScrollSettings.Direction.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Slider(value: $speed, in: ScrollSettings.speeds, step: 0.25) {
                    Text(words("Speed"))
                } minimumValueLabel: {
                    Text(words("Slow"))
                } maximumValueLabel: {
                    Text(words("Fast"))
                }
                LabeledContent(words("Compared with this Mac"), value: speed.formatted(.percent))
            } header: {
                Text(words("Scrolling"))
            } footer: {
                SettingsNote(words("For apps on the phone, with the trackpad and the mouse wheel. Home, the App Switcher and the swipe back always follow your fingers."))
            }
        }
        .settingsPane()
    }
}

private extension ScrollSettings.Direction {
    var title: String {
        switch self {
        case .mac: words("Same as this Mac")
        case .natural: words("Content follows the fingers")
        case .reversed: words("Content goes the other way")
        }
    }
}
