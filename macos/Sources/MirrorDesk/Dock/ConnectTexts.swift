import SwiftUI

/// What the texts need. The view below draws nothing else.
@MainActor
final class ConnectModel: ObservableObject {
    @Published var screen: ConnectScreen?
    /// The wallpaper is dark, so letters on it are light.
    @Published var isOnDark = false
    var onAction: (ConnectScreen.Action) -> Void = { _ in }
}

/// The texts, the ticks and the buttons, in the middle of the window.
struct ConnectTexts: View {
    @ObservedObject var model: ConnectModel
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            if let screen = model.screen {
                Group {
                    if let name = screen.name { connecting(screen, name) } else { waiting(screen) }
                }
                // Another title is another text: both cross in place. The same title only changes its details.
                .id(screen.name == nil ? screen.title : "name")
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 22)
        .animation(.easeInOut(duration: 0.35), value: model.screen)
    }

    /// Letters on the wallpaper or on the blurred picture.
    private var ink: Color { model.isOnDark ? .white : .black }

    private func connecting(_ screen: ConnectScreen, _ name: String) -> some View {
        VStack(spacing: 6) {
            Text(screen.title).font(.system(size: 15)).foregroundStyle(ink.opacity(contrast == .increased ? 1 : 0.62))
            FillingName(name: name, progress: screen.progress, ink: ink, isStrong: contrast == .increased)
            Text(screen.text).font(.system(size: 13)).foregroundStyle(ink.opacity(contrast == .increased ? 1 : 0.75)).frame(minHeight: 34, alignment: .top).padding(.top, 6)
            buttons(screen)
        }
        .multilineTextAlignment(.center)
    }

    private func waiting(_ screen: ConnectScreen) -> some View {
        VStack(spacing: 8) {
            if let symbol = screen.symbol {
                Image(systemName: symbol).font(.system(size: 38, weight: .light)).foregroundStyle(.secondary).padding(.bottom, 6)
                    .accessibilityHidden(true)
            }
            if let code = screen.code { QRCode(text: code).padding(.bottom, 8) }
            Text(screen.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary)
            if !screen.text.isEmpty { Text(screen.text).font(.system(size: 13)).foregroundStyle(.secondary) }
            if !screen.ticks.isEmpty { ticks(screen.ticks).padding(.top, 10) }
            buttons(screen).padding(.top, 10)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.disabled)
    }

    private func ticks(_ ticks: [ConnectScreen.Tick]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(ticks, id: \.label) { tick in
                HStack(spacing: 8) {
                    Group {
                        switch tick.state {
                        case .waiting: Image(systemName: "circle").foregroundStyle(.tertiary)
                        case .working: ProgressView().controlSize(.small)
                        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    }
                    .frame(width: 18, height: 18)
                    Text(tick.label).font(.system(size: 13)).foregroundStyle(tick.state == .waiting ? .secondary : .primary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tick.label)
                .accessibilityValue(tick.state == .done ? words("Done") : tick.state == .working ? words("Working") : words("Not started"))
            }
        }
    }

    @ViewBuilder private func buttons(_ screen: ConnectScreen) -> some View {
        if screen.action != nil || screen.secondAction != nil {
            VStack(spacing: 8) {
                if let action = screen.action {
                    Button(action.label) { model.onAction(action) }.modifier(MainButton()).keyboardShortcut(.defaultAction)
                }
                if let action = screen.secondAction {
                    Button(action.label) { model.onAction(action) }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct MainButton: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.buttonStyle(.glass).controlSize(.large)
        } else {
            content.buttonStyle(.bordered).controlSize(.large)
        }
    }
}

/// The phone's name in pale letters, which fill from the bottom to the top. That is the progress bar.
private struct FillingName: View {
    let name: String
    let progress: Double
    let ink: Color
    let isStrong: Bool

    var body: some View {
        let text = Text(name).font(.system(size: 27, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5)
        text.foregroundStyle(ink.opacity(isStrong ? 0.55 : 0.34))
            .overlay {
                text.foregroundStyle(ink.opacity(isStrong ? 1 : 0.82))
                    .mask(alignment: .bottom) { GeometryReader { space in
                        Rectangle().frame(height: space.size.height * progress).frame(maxHeight: .infinity, alignment: .bottom)
                    } }
                    .animation(.easeOut(duration: 0.4), value: progress)
                    .accessibilityHidden(true)
            }
            .accessibilityValue(words("\(Int(progress * 100)) percent"))
    }
}
