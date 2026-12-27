import AppKit
import MirrorLink
import MirrorRenderer
import SwiftUI

/// Modern macOS 27 Liquid Glass Quick Settings sheet overlaid in the phone window.
/// Mirrors Control Center proportions: a 2x2 toggle grid above tactile capsule sliders.
struct QuickSettingsView: View {
    @ObservedObject var model: QuickSettingsModel
    @Environment(\.colorSchemeContrast) private var contrast
    let topInset: CGFloat

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .onTapGesture { model.close() }
                .accessibilityHidden(true)

            panel
                .padding(.top, max(topInset + 8, 20))
                .padding(.horizontal, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var panel: some View {
        VStack(spacing: 14) {
            header
            if model.isUnsupported {
                unsupported
            } else if model.isLoading && !model.hasData {
                loading
            } else {
                controls
            }
        }
        .padding(16)
        .frame(maxWidth: 320)
        .modifier(QuickPanelGlass(isHighContrast: contrast == .increased))
    }

    private var header: some View {
        HStack {
            Text(words("Quick Settings"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer()
            Button {
                model.close()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(ClosePillStyle())
            .accessibilityLabel(words("Close"))
        }
    }

    private var loading: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(words("Reading phone settings..."))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    private var unsupported: some View {
        VStack(spacing: 6) {
            Image(systemName: "cable.connector")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(words("Update Mirror on the phone"))
                .font(.subheadline.weight(.semibold))
            Text(words("Connect the cable once so Mirror on the phone supports Quick Settings."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: columns, spacing: 10) {
                QuickToggleTile(title: words("Wi-Fi"), state: model.wifi, tint: .blue, highContrast: contrast == .increased) {
                    Image(systemName: "wifi").font(.system(size: 14, weight: .semibold))
                } action: { model.toggle(.wifi) }

                QuickToggleTile(title: words("Bluetooth"), state: model.bluetooth, tint: .blue, highContrast: contrast == .increased) {
                    BluetoothMark().stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                        .frame(width: 11, height: 15)
                } action: { model.toggle(.bluetooth) }

                QuickToggleTile(title: words("Do Not Disturb"), state: model.doNotDisturb, tint: .indigo, highContrast: contrast == .increased) {
                    Image(systemName: "moon.fill").font(.system(size: 13, weight: .semibold))
                } action: { model.toggle(.doNotDisturb) }

                QuickToggleTile(title: words("Flashlight"), state: model.flashlight, tint: .orange, highContrast: contrast == .increased) {
                    Image(systemName: model.flashlight == true ? "flashlight.on.fill" : "flashlight.off.fill")
                        .font(.system(size: 14, weight: .semibold))
                } action: { model.toggle(.flashlight) }
            }

            VStack(spacing: 10) {
                QuickSliderBar(
                    label: words("Brightness"),
                    symbol: "sun.max.fill",
                    value: model.brightness,
                    highContrast: contrast == .increased
                ) { model.setSlider(.brightness, to: $0) }

                QuickSliderBar(
                    label: words("Volume"),
                    symbol: (model.volume ?? 0) <= 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    value: model.volume,
                    highContrast: contrast == .increased
                ) { model.setSlider(.volume, to: $0) }
            }
        }
    }
}

/// One rounded Control Center toggle tile with circular icon badge and crisp active tint.
private struct QuickToggleTile<Icon: View>: View {
    let title: String
    let state: Bool?
    let tint: Color
    let highContrast: Bool
    @ViewBuilder let icon: () -> Icon
    let action: () -> Void

    @State private var isHovered = false

    private var isOn: Bool { state == true }
    private var statusText: String {
        switch state {
        case true: words("On")
        case false: words("Off")
        case nil: words("Unavailable")
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(isOn ? tint : Color.primary.opacity(0.14))
                        .frame(width: 30, height: 30)
                    icon()
                        .foregroundStyle(isOn ? Color.white : Color.primary.opacity(state == nil ? 0.35 : 0.85))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(statusText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tileFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.primary.opacity(highContrast ? 0.4 : (isOn ? 0.22 : 0.1)), lineWidth: highContrast ? 1.2 : 0.75)
            )
            .opacity(state == nil ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .disabled(state == nil)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(statusText)
        .accessibilityAddTraits(.isButton)
    }

    private var tileFill: Color {
        if isOn { return tint.opacity(isHovered ? 0.28 : 0.22) }
        return Color.primary.opacity(isHovered ? 0.14 : 0.08)
    }
}

/// Tactile macOS 27 Control Center capsule slider with embedded symbol and live percentage.
private struct QuickSliderBar: View {
    let label: String
    let symbol: String
    let value: Double?
    let highContrast: Bool
    let onChange: (Double) -> Void

    @State private var isDragging = false

    private var fraction: CGFloat { CGFloat((value ?? 0) / 100) }
    private var percentText: String { value.map { "\(Int($0.rounded()))%" } ?? words("Unavailable") }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let fillWidth = max(34, width * fraction)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.12))
                if value != nil {
                    Capsule()
                        .fill(Color.white.opacity(highContrast ? 0.96 : 0.88))
                        .frame(width: min(width, fillWidth))
                }
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(value != nil ? Color.black.opacity(0.78) : Color.secondary)
                        .frame(width: 20)
                    Spacer()
                    Text(percentText)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(fraction > 0.78 && value != nil ? Color.black.opacity(0.75) : Color.primary.opacity(0.8))
                }
                .padding(.horizontal, 11)
            }
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.primary.opacity(highContrast ? 0.42 : 0.12), lineWidth: highContrast ? 1.2 : 0.75)
            )
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard value != nil else { return }
                        isDragging = true
                        let pct = Double(min(max(drag.location.x / width, 0), 1)) * 100
                        onChange(pct)
                    }
                    .onEnded { _ in isDragging = false }
            )
            .opacity(value == nil ? 0.55 : 1)
        }
        .frame(height: 34)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(percentText)
        .accessibilityAdjustableAction { direction in
            guard let current = value else { return }
            let delta: Double = direction == .increment ? 10 : -10
            onChange(min(max(current + delta, 0), 100))
        }
    }
}

private struct ClosePillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.secondary)
            .background(Color.primary.opacity(configuration.isPressed ? 0.2 : 0.1), in: Circle())
            .contentShape(Circle())
    }
}

private struct QuickPanelGlass: ViewModifier {
    let isHighContrast: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: .rect(cornerRadius: 28))
                .overlay(shape.strokeBorder(Color.primary.opacity(isHighContrast ? 0.45 : 0.14), lineWidth: isHighContrast ? 1.5 : 0.75))
                .shadow(color: .black.opacity(0.22), radius: 22, y: 10)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(isHighContrast ? 0.45 : 0.14), lineWidth: isHighContrast ? 1.5 : 0.75))
                .shadow(color: .black.opacity(0.22), radius: 22, y: 10)
        }
    }
}
