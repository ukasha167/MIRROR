import MirrorRenderer
import SwiftUI

/// The pieces of Control Centre: clear glass with light on its upper and lower edge. One that is on is white.
struct QuickGlass<Outline: InsettableShape>: ViewModifier {
    let shape: Outline
    var isOn = false
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .background { shape.fill(.white.opacity(isOn ? 0.97 : 0.15)) }
            .overlay { if !isOn { rim } }
            .modifier(ClearGlass(shape: shape))
            .animation(.easeOut(duration: 0.2), value: isOn)
    }

    private var rim: some View {
        let light = contrast == .increased ? 1 : 0.6
        return ZStack {
            shape.strokeBorder(LinearGradient(stops: [
                .init(color: .white.opacity(light), location: 0), .init(color: .white.opacity(light * 0.3), location: 0.12),
                .init(color: .white.opacity(light * 0.3), location: 0.88), .init(color: .white.opacity(light), location: 1),
            ], startPoint: .top, endPoint: .bottom), lineWidth: contrast == .increased ? 1.6 : 0.9)
        }
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}

private struct ClearGlass<Outline: Shape>: ViewModifier {
    let shape: Outline

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.clear, in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
    }
}

/// A piece gets a little smaller while it is pressed.
struct QuickPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !MotionSettings.reducesMotion ? 0.94 : 1)
            .animation(.spring(duration: 0.28), value: configuration.isPressed)
    }
}
