import AppKit
import SwiftUI

/// The buttons in Mirror's glass panels, as Live Activities and Control Centre of macOS 27 have them: capsules of one
/// height, the main one in the accent colour and the others in a pale fill. No glass on glass. SwiftUI's own bordered
/// buttons get small corners in a panel, whatever shape they are given.
struct PanelButton: ButtonStyle {
    enum Kind { case main, quiet }
    enum Size {
        case small, regular

        var height: CGFloat { self == .small ? 24 : 34 }
        var font: Font { self == .small ? .subheadline.weight(.medium) : .body.weight(.medium) }
        var inset: CGFloat { self == .small ? 11 : 14 }
    }

    var kind = Kind.quiet
    var size = Size.regular
    /// As wide as there is room, so buttons in one row share it.
    var fills = true

    func makeBody(configuration: Configuration) -> some View { Face(style: self, configuration: configuration) }

    private struct Face: View {
        let style: PanelButton
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorSchemeContrast) private var contrast

        var body: some View {
            configuration.label
                .font(style.size.font)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(style.kind == .main ? Color.white : .primary)
                .padding(.horizontal, style.size.inset)
                .frame(maxWidth: style.fills ? .infinity : nil)
                .frame(height: style.size.height)
                .background(fill, in: Capsule())
                .overlay { if contrast == .increased { Capsule().strokeBorder(Color.primary.opacity(0.5)) } }
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.4)
        }

        private var fill: Color {
            switch style.kind {
            case .main: .accentColor.opacity(configuration.isPressed ? 0.75 : 1)
            case .quiet: .primary.opacity(configuration.isPressed ? 0.22 : 0.12)
            }
        }
    }
}

extension NSButton {
    /// The same shape for a button of AppKit. Before macOS 26 it keeps the system's corners.
    func makeCapsule() {
        if #available(macOS 26.0, *) { borderShape = .capsule }
    }
}
