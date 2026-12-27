import AppKit
import MirrorLink
import SwiftUI

/// Modern macOS 27 Liquid Glass Now Playing card inside the menu bar panel.
struct NowPlayingCard: View {
    let item: NowPlayingItem
    let onCommand: (MediaAction) -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 12) {
            artwork
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                mediaButton(symbol: "backward.fill", label: words("Previous"), prominent: false) {
                    onCommand(.previous)
                }
                mediaButton(
                    symbol: item.isPlaying ? "pause.fill" : "play.fill",
                    label: item.isPlaying ? words("Pause") : words("Play"),
                    prominent: true
                ) {
                    onCommand(.toggle)
                }
                mediaButton(symbol: "forward.fill", label: words("Next"), prominent: false) {
                    onCommand(.next)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.primary.opacity(contrast == .increased ? 0.12 : 0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(contrast == .increased ? 0.42 : 0.12),
                    lineWidth: contrast == .increased ? 1.25 : 0.75
                )
        )
    }

    @ViewBuilder
    private var artwork: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if !item.artwork.isEmpty, let image = NSImage(data: item.artwork) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 44, height: 44)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
        } else {
            ZStack {
                shape.fill(Color.accentColor.opacity(0.18))
                Image(systemName: "music.note")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .frame(width: 44, height: 44)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        }
    }

    private func mediaButton(symbol: String, label: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 13 : 11, weight: .semibold))
                .frame(width: prominent ? 30 : 26, height: prominent ? 30 : 26)
                .background(
                    Circle().fill(prominent ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
        .foregroundStyle(prominent ? Color.accentColor : Color.primary)
        .accessibilityLabel(label)
        .help(label)
    }
}

/// Compact one-time verification code card inside the menu bar panel.
struct OTPPanelCard: View {
    let event: OTPEvent
    let onCopy: () -> Void
    @State private var copied = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.18)).frame(width: 30, height: 30)
                Image(systemName: "key.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(event.service ?? words("One-Time Code"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(Self.grouped(event.code))
                    .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.primary)
            }
            Spacer()
            Button {
                onCopy()
                copied = true
            } label: {
                Label(copied ? words("Copied") : words("Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.accentColor, in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.primary.opacity(contrast == .increased ? 0.12 : 0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(contrast == .increased ? 0.42 : 0.12),
                    lineWidth: contrast == .increased ? 1.25 : 0.75
                )
        )
    }

    static func grouped(_ code: String) -> String {
        guard code.count == 6 else { return code }
        let mid = code.index(code.startIndex, offsetBy: 3)
        return "\(code[..<mid]) \(code[mid...])"
    }
}
