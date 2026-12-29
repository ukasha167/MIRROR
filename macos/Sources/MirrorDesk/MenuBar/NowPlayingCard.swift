import AppKit
import MirrorLink
import MirrorRenderer
import SwiftUI

/// What plays on the phone, as Control Centre of macOS 27 shows it: the cover over its own blurred colours, the place in
/// the song, and buttons without a frame.
struct NowPlayingCard: View {
    let item: NowPlayingItem
    let onCommand: (MediaAction) -> Void
    let onSeek: (TimeInterval) -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                CoverView(data: item.artwork, side: 58, corner: 12)
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.headline).lineLimit(1)
                    Text(item.artist.isEmpty ? item.appLabel : item.artist).font(.subheadline).opacity(0.75).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Image(systemName: "waveform")
                    .font(.system(size: 17, weight: .medium))
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: item.isPlaying && !MotionSettings.reducesMotion)
                    .opacity(item.isPlaying ? 0.9 : 0.4)
                    .accessibilityHidden(true)
            }
            // Another song ends a drag: the hand meant the last one.
            if item.canSeek { SongProgress(item: item, onSeek: onSeek).id(item.app + item.title) }
            MediaButtons(isPlaying: item.isPlaying, size: 22, spacing: 34, onCommand: onCommand)
        }
        .padding(14)
        .foregroundStyle(.white)
        .background { CoverBackdrop(data: item.artwork) }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(contrast == .increased ? 0.6 : 0.14), lineWidth: contrast == .increased ? 1.5 : 0.75)
        }
        .environment(\.colorScheme, .dark)
    }
}

struct CoverView: View {
    let data: Data
    let side: CGFloat
    let corner: CGFloat

    var body: some View {
        Group {
            if let image = data.isEmpty ? nil : NSImage(data: data) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.16)
                    Image(systemName: "music.note").font(.system(size: side * 0.42, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// The colours of the cover, dark enough for white words.
struct CoverBackdrop: View {
    let data: Data

    var body: some View {
        ZStack {
            Color(white: 0.17)
            if let image = data.isEmpty ? nil : NSImage(data: data) {
                GeometryReader { room in
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: room.size.width, height: room.size.height).scaleEffect(1.4).blur(radius: 34, opaque: true).saturation(1.3)
                }
                Color.black.opacity(0.42)
            }
        }
        .accessibilityHidden(true)
    }
}

struct MediaButtons: View {
    let isPlaying: Bool
    let size: CGFloat
    let spacing: CGFloat
    let onCommand: (MediaAction) -> Void

    var body: some View {
        HStack(spacing: spacing) {
            button("backward.fill", words("Previous"), size, .previous)
            button(isPlaying ? "pause.fill" : "play.fill", isPlaying ? words("Pause") : words("Play"), size * 1.4, .toggle)
            button("forward.fill", words("Next"), size, .next)
        }
        // The arrows of a player point the same way in every language.
        .environment(\.layoutDirection, .leftToRight)
    }

    private func button(_ symbol: String, _ name: String, _ size: CGFloat, _ action: MediaAction) -> some View {
        Button { onCommand(action) } label: {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                .frame(width: size * 1.6, height: size * 1.45).contentShape(Rectangle())
        }
        .buttonStyle(PressedSymbol())
        .accessibilityLabel(name)
        .help(name)
    }
}

/// A symbol without a frame gets a round light behind it while it is pressed, and shrinks a little.
struct PressedSymbol: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background { Circle().fill(.white.opacity(configuration.isPressed ? 0.18 : 0)).scaleEffect(1.25) }
            .scaleEffect(configuration.isPressed && !MotionSettings.reducesMotion ? 0.88 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}
