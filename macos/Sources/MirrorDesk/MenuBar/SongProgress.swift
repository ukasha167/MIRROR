import MirrorRenderer
import SwiftUI

/// The place in the song. The hand moves it: the bar gets thicker under the pointer, as in Control Centre, and the phone
/// jumps when the hand lets go.
struct SongProgress: View {
    let item: NowPlayingItem
    let onSeek: (TimeInterval) -> Void
    /// Where the hand holds it, in seconds.
    @GestureState private var held: TimeInterval?
    @State private var isUnderPointer = false

    /// How far VoiceOver goes with each step.
    private static let step: TimeInterval = 10
    /// Higher than the bar, so that the hand finds it.
    private static let grip: CGFloat = 18

    var body: some View {
        // It moves only while the song does.
        TimelineView(.animation(minimumInterval: 1, paused: !item.isPlaying || held != nil)) { time in
            let place = held ?? item.position(at: time.date)
            VStack(spacing: 0) {
                GeometryReader { room in
                    bar(place / item.duration, width: room.size.width)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .updating($held) { hand, held, _ in held = Self.place(hand.location.x, of: room.size.width, in: item.duration) }
                            .onEnded { onSeek(Self.place($0.location.x, of: room.size.width, in: item.duration)) })
                }
                .frame(height: Self.grip)
                .onHover { isUnderPointer = $0 }
                HStack {
                    Text(Self.clock(place))
                    Spacer()
                    Text("-" + Self.clock(item.duration - place))
                }
                .font(.caption2.weight(.medium)).monospacedDigit().opacity(held == nil ? 0.65 : 1)
            }
        }
        // A song goes from left to right in every language.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words("Progress"))
        .accessibilityValue(Self.clock(item.position(at: Date())))
        .accessibilityAdjustableAction { way in
            let place = item.position(at: Date())
            switch way {
            case .increment: onSeek(min(item.duration, place + Self.step))
            case .decrement: onSeek(max(0, place - Self.step))
            @unknown default: break
            }
        }
    }

    private func bar(_ share: Double, width: CGFloat) -> some View {
        let isThick = isUnderPointer || held != nil
        return ZStack(alignment: .leading) {
            Rectangle().fill(.white.opacity(0.25))
            Rectangle().fill(.white.opacity(isThick ? 1 : 0.9)).frame(width: width * min(1, max(0, share)))
        }
        .clipShape(Capsule())
        .frame(height: isThick ? 10 : 6)
        .animation(MotionSettings.reducesMotion ? nil : .spring(duration: 0.25), value: isThick)
    }

    /// The second under the hand, which may be past either end.
    static func place(_ x: CGFloat, of width: CGFloat, in duration: TimeInterval) -> TimeInterval {
        width > 0 ? duration * min(1, max(0, x / width)) : 0
    }

    static func clock(_ time: TimeInterval) -> String {
        let seconds = max(0, Int(time))
        let (hours, rest) = (seconds / 3600, seconds % 3600)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, rest / 60, rest % 60) : String(format: "%d:%02d", rest / 60, rest % 60)
    }
}
