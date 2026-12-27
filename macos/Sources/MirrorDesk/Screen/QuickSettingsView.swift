import AppKit
import MirrorLink
import MirrorRenderer
import SwiftUI

/// The phone's quick settings as Control Centre of iOS 27 draws them: pieces of clear glass on the blurred, dark
/// screen, without a window around them. A click beside them closes it, and so does a push up.
struct QuickSettingsView: View {
    @ObservedObject var model: QuickSettingsModel
    let topInset: CGFloat
    var onPush: (QuickPull) -> Void = { _ in }
    @State private var hand = HandSpeed()

    var body: some View {
        GeometryReader { room in
            let layout = QuickSettingsLayout(room.size, topInset: topInset)
            ZStack(alignment: layout.isWide ? .topTrailing : .top) {
                Color.black.opacity(0.58).contentShape(Rectangle())
                    .gesture(push)
                    .accessibilityElement()
                    .accessibilityLabel(words("Close"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { model.close() }
                Group {
                    if model.isUnsupported { unsupported(layout) } else { QuickGrid(model: model, layout: layout) }
                }
                .padding(.top, layout.top)
                .padding(.horizontal, layout.margin)
                .scaleEffect(MotionSettings.reducesMotion ? 1 : 0.86 + 0.14 * model.share, anchor: layout.isWide ? .topTrailing : .top)
                .animation(.spring(duration: 0.38, bounce: 0.22), value: model.isOpen)
            }
            .frame(width: room.size.width, height: room.size.height, alignment: layout.isWide ? .topTrailing : .top)
        }
        .environment(\.colorScheme, .dark)
    }

    private var push: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                hand.moved(to: CGVector(dx: 0, dy: -drag.translation.height), at: drag.time.timeIntervalSinceReferenceDate)
                if -drag.translation.height >= QuickPull.decision { onPush(.moved(-drag.translation.height)) }
            }
            .onEnded { drag in
                let speed = hand.at(drag.time.timeIntervalSinceReferenceDate).dy
                hand = HandSpeed()
                let isClick = max(abs(drag.translation.width), abs(drag.translation.height)) < QuickPull.decision
                onPush(.ended(goes: isClick || QuickPull.goes(-drag.translation.height, speed: speed)))
            }
    }

    private func unsupported(_ layout: QuickSettingsLayout) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "cable.connector").font(.system(size: 26, weight: .light)).accessibilityHidden(true)
            Text(words("Update Mirror on the phone")).font(.headline)
            Text(words("Connect the cable once so Mirror on the phone supports Quick Settings."))
                .font(.subheadline).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(width: layout.side)
        .modifier(QuickGlass(shape: RoundedRectangle(cornerRadius: layout.corner, style: .continuous)))
        .accessibilityElement(children: .combine)
    }
}

/// The arrangement of an iPhone's first page.
private struct QuickGrid: View {
    @ObservedObject var model: QuickSettingsModel
    let layout: QuickSettingsLayout

    var body: some View {
        VStack(spacing: 0) {
            QuickStatus(status: model.status, layout: layout)
            if #available(macOS 26.0, *) {
                GlassEffectContainer(spacing: 0) { grid }
            } else {
                grid
            }
        }
        .foregroundStyle(.white)
    }

    private var grid: some View {
        VStack(spacing: layout.gap) {
            HStack(spacing: layout.gap) {
                QuickConnections(model: model, layout: layout)
                QuickMusic(item: model.nowPlaying, layout: layout, onCommand: model.onMedia)
            }
            HStack(spacing: layout.gap) {
                VStack(spacing: layout.gap) {
                    HStack(spacing: layout.gap) {
                        QuickCircle(name: words("Flashlight"), symbol: model.flashlight == true ? "flashlight.on.fill" : "flashlight.off.fill",
                                    state: model.flashlight, stateName: model.name(of: model.flashlight), layout: layout) { model.toggle(.flashlight) }
                        QuickCircle(name: words("Settings"), symbol: "gearshape.fill", layout: layout) {
                            model.close()
                            model.onSettings()
                        }
                    }
                    QuickPill(name: words("Do Not Disturb"), symbol: "moon.fill", tint: .quickIndigo, state: model.doNotDisturb,
                              stateName: model.name(of: model.doNotDisturb), layout: layout) { model.toggle(.doNotDisturb) }
                }
                slider(words("Brightness"), model.brightness, .brightness, .quickSun) { Image(systemName: "sun.max.fill") }
                slider(words("Volume"), model.volume, .volume, .quickSpeaker) {
                    // One symbol for all values: another one for each step would flicker under the hand.
                    if model.volume == 0 {
                        Image(systemName: "speaker.slash.fill")
                    } else {
                        Image(systemName: "speaker.wave.3.fill", variableValue: (model.volume ?? 0) / 100)
                    }
                }
            }
        }
    }

    private func slider(_ name: String, _ value: Double?, _ control: QuickControl, _ tint: Color, @ViewBuilder sign: @escaping () -> some View) -> some View {
        QuickSlider(name: name, value: value, tint: tint, layout: layout, sign: sign, onHold: { model.hold(control, $0) }) { model.setSlider(control, to: $0) }
    }
}
