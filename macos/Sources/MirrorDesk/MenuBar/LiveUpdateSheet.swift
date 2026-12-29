import AppKit
import SwiftUI

/// What a click on a pill opens: the notification as a Live Activity, with its buttons.
struct LiveUpdateSheet: View {
    let update: LiveUpdateItem
    let onAction: (Int) -> Void
    let onOpen: () -> Void
    let onTalk: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    private var tint: Color {
        guard update.accentColor != 0 else { return .accentColor }
        return Self.readable(update.accentColor, onDark: scheme == .dark)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                appIcon
                VStack(alignment: .leading, spacing: 1) {
                    Text(update.appLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(update.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
                Spacer()
                if let status = update.badge() {
                    Text(status)
                        .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .foregroundStyle(tint)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(tint.opacity(0.16), in: Capsule())
                }
            }

            if !update.text.isEmpty {
                Text(update.text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            if let progress = update.progress {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.12))
                        Capsule()
                            .fill(tint)
                            .frame(width: max(12, proxy.size.width * CGFloat(progress) / 100.0))
                    }
                }
                .frame(height: 8)
                .accessibilityLabel(words("Progress"))
                .accessibilityValue("\(progress)%")
            }

            buttons
        }
        .padding(18)
        .frame(width: 312)
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(Color.primary.opacity(contrast == .increased ? 0.4 : 0), lineWidth: 1.5)
        )
    }

    /// One other button goes beside the main one. More of them get a row of their own, so that no name is cut.
    @ViewBuilder private var buttons: some View {
        let main = Button(update.isCall ? words("Talk on This Mac") : words("Open in Mirror"), action: update.isCall ? onTalk : onOpen)
            .buttonStyle(PanelButton(kind: .main))
        if update.actions.count == 1 {
            HStack(spacing: 8) { others; main }
        } else {
            VStack(spacing: 8) {
                if !update.actions.isEmpty { HStack(spacing: 8) { others } }
                main
            }
        }
    }

    private var others: some View {
        ForEach(Array(update.actions.enumerated()), id: \.offset) { index, label in
            Button(label) { onAction(index) }.buttonStyle(PanelButton()).help(label)
        }
    }

    /// Apps choose their colour for a white or a black shade. Mixed with white or black until it stands out here.
    static func readable(_ argb: UInt32, onDark: Bool) -> Color {
        var parts = [16, 8, 0].map { Double((argb >> $0) & 0xff) / 255 }
        let light = 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        let wanted = onDark ? max(light, 0.55) : min(light, 0.45)
        if onDark, light < wanted {
            let share = (wanted - light) / (1 - light)
            parts = parts.map { $0 + (1 - $0) * share }
        } else if light > wanted {
            parts = parts.map { $0 * wanted / light }
        }
        return Color(red: parts[0], green: parts[1], blue: parts[2])
    }

    @ViewBuilder
    private var appIcon: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        if !update.icon.isEmpty, let image = NSImage(data: update.icon) {
            Image(nsImage: image)
                .resizable()
                .frame(width: 34, height: 34)
                .clipShape(shape)
        } else {
            ZStack {
                shape.fill(tint.opacity(0.18))
                Image(systemName: update.chronometerEnd != nil ? "timer" : "bolt.horizontal.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 34, height: 34)
        }
    }
}
