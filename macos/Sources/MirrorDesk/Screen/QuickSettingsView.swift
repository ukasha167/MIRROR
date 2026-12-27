import AppKit
import MirrorLink
import MirrorRenderer
import SwiftUI

/// The phone's quick settings as Control Centre of iOS 27 draws them: pieces of glass on the blurred screen, without a
/// window around them. A click beside them closes it.
struct QuickSettingsView: View {
    @ObservedObject var model: QuickSettingsModel
    let topInset: CGFloat

    var body: some View {
        GeometryReader { room in
            let layout = QuickSettingsLayout(room.size, topInset: topInset)
            ZStack(alignment: layout.isWide ? .topTrailing : .top) {
                Button { model.close() } label: { Color.black.opacity(layout.isWide ? 0.12 : 0.28).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(words("Close"))
                Group {
                    if model.isUnsupported { unsupported(layout) } else { QuickGrid(model: model, layout: layout) }
                }
                .padding(.top, layout.top)
                .padding(.horizontal, layout.margin)
                .scaleEffect(model.isOpen || MotionSettings.reducesMotion ? 1 : 0.86, anchor: layout.isWide ? .topTrailing : .top)
                .animation(.spring(duration: 0.38, bounce: 0.22), value: model.isOpen)
            }
            .frame(width: room.size.width, height: room.size.height, alignment: layout.isWide ? .topTrailing : .top)
        }
        .environment(\.colorScheme, .dark)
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
        .modifier(QuickGlass(corner: 28))
        .accessibilityElement(children: .combine)
    }
}

private struct QuickGrid: View {
    @ObservedObject var model: QuickSettingsModel
    let layout: QuickSettingsLayout

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 0) { grid }
        } else {
            grid
        }
    }

    private var grid: some View {
        VStack(spacing: layout.gap) {
            HStack(spacing: layout.gap) {
                VStack(spacing: layout.gap) {
                    pill(words("Wi-Fi"), model.wifi, .blue, .wifi) { Image(systemName: "wifi") }
                    pill(words("Bluetooth"), model.bluetooth, .blue, .bluetooth) {
                        BluetoothMark().stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                            .frame(width: layout.cell * 0.17, height: layout.cell * 0.26)
                    }
                }
                QuickMusic(item: model.nowPlaying, layout: layout, onCommand: model.onMedia)
            }
            HStack(spacing: layout.gap) {
                VStack(spacing: layout.gap) {
                    pill(words("Do Not Disturb"), model.doNotDisturb, .indigo, .doNotDisturb) { Image(systemName: "moon.fill") }
                    pill(words("Flashlight"), model.flashlight, .orange, .flashlight) {
                        Image(systemName: model.flashlight == true ? "flashlight.on.fill" : "flashlight.off.fill")
                    }
                }
                QuickSlider(name: words("Brightness"), symbol: "sun.max.fill", value: model.brightness, layout: layout) {
                    model.setSlider(.brightness, to: $0)
                }
                QuickSlider(name: words("Volume"), symbol: Self.speaker(model.volume), value: model.volume, layout: layout) {
                    model.setSlider(.volume, to: $0)
                }
            }
        }
        .foregroundStyle(.white)
    }

    private func pill(_ name: String, _ state: Bool?, _ tint: Color, _ control: QuickControl, @ViewBuilder icon: @escaping () -> some View) -> some View {
        QuickPill(name: name, state: state, tint: tint, layout: layout, icon: icon) { model.toggle(control) }
    }

    private static func speaker(_ volume: Double?) -> String {
        switch volume ?? 0 {
        case ...0: "speaker.slash.fill"
        case ..<34: "speaker.wave.1.fill"
        case ..<67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }
}

/// Two cells wide: the round sign, which has the colour while it is on, and the name with its state.
private struct QuickPill<Icon: View>: View {
    let name: String
    let state: Bool?
    let tint: Color
    let layout: QuickSettingsLayout
    @ViewBuilder let icon: () -> Icon
    let action: () -> Void

    private var stateName: String { state.map { $0 ? words("On") : words("Off") } ?? words("Unavailable") }

    var body: some View {
        let sign = layout.cell * 0.68
        Button(action: action) {
            HStack(spacing: layout.cell * 0.13) {
                ZStack {
                    Circle().fill(state == true ? AnyShapeStyle(tint) : AnyShapeStyle(.white.opacity(0.18)))
                    icon().font(.system(size: layout.cell * 0.29, weight: .medium)).contentTransition(.symbolEffect(.replace))
                }
                .frame(width: sign, height: sign)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: max(10.5, layout.cell * 0.185), weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                    Text(stateName).font(.system(size: max(9.5, layout.cell * 0.165))).foregroundStyle(.white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.leading, (layout.cell - sign) / 2)
            .padding(.trailing, 8)
            .frame(width: layout.double, height: layout.cell)
            .contentShape(Capsule())
        }
        .buttonStyle(QuickPress(corner: layout.cell / 2))
        .animation(.easeOut(duration: 0.18), value: state)
        .disabled(state == nil)
        .opacity(state == nil ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(stateName)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, action)
    }
}

/// Two by two cells with what plays on the phone.
private struct QuickMusic: View {
    let item: NowPlayingItem?
    let layout: QuickSettingsLayout
    let onCommand: (MediaAction) -> Void

    var body: some View {
        let unit = layout.double
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                CoverView(data: item?.artwork ?? Data(), side: unit * 0.34, corner: unit * 0.075)
                Spacer(minLength: 0)
                if item?.isPlaying == true {
                    Image(systemName: "waveform").font(.system(size: unit * 0.11, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                        .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !MotionSettings.reducesMotion)
                        .accessibilityHidden(true)
                }
            }
            Spacer(minLength: 2)
            Text(item?.title ?? words("Not Playing")).font(.system(size: max(10.5, unit * 0.088), weight: .semibold)).lineLimit(1)
            if let item {
                Text(item.artist.isEmpty ? item.appLabel : item.artist).font(.system(size: max(9.5, unit * 0.078)))
                    .foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            Spacer(minLength: 2)
            MediaButtons(isPlaying: item?.isPlaying == true, size: unit * 0.105, spacing: unit * 0.09, onCommand: onCommand)
                .frame(maxWidth: .infinity)
                .disabled(item == nil)
                .opacity(item == nil ? 0.4 : 1)
        }
        .padding(unit * 0.095)
        .frame(width: unit, height: unit)
        .modifier(QuickGlass(corner: layout.cell * 0.42))
    }
}

/// One cell wide and two high. It fills from below, and the sign turns dark when the light part reaches it.
private struct QuickSlider: View {
    let name: String
    let symbol: String
    let value: Double?
    let layout: QuickSettingsLayout
    let onChange: (Double) -> Void
    @State private var isHeld = false

    private var share: CGFloat { CGFloat((value ?? 0) / 100) }
    private var percent: String { value.map { "\(Int($0.rounded()))%" } ?? words("Unavailable") }

    var body: some View {
        let height = layout.double
        ZStack(alignment: .bottom) {
            Rectangle().fill(.white.opacity(0.001))
            Rectangle().fill(.white.opacity(0.94)).frame(height: height * share)
            Image(systemName: symbol)
                .font(.system(size: layout.cell * 0.32, weight: .medium))
                .foregroundStyle(share > 0.2 ? Color.black.opacity(0.62) : .white)
                .contentTransition(.symbolEffect(.replace))
                .frame(height: layout.cell * 0.4)
                .padding(.bottom, layout.cell * 0.26)
        }
        .frame(width: layout.cell, height: height)
        .clipShape(RoundedRectangle(cornerRadius: layout.cell * 0.42, style: .continuous))
        .modifier(QuickGlass(corner: layout.cell * 0.42))
        .scaleEffect(isHeld && !MotionSettings.reducesMotion ? 1.04 : 1)
        .animation(.spring(duration: 0.3), value: isHeld)
        .contentShape(RoundedRectangle(cornerRadius: layout.cell * 0.42, style: .continuous))
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { drag in
                guard value != nil else { return }
                isHeld = true
                onChange(Double(1 - drag.location.y / height) * 100)
            }
            .onEnded { _ in isHeld = false })
        .help("\(name): \(percent)")
        .opacity(value == nil ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(percent)
        .accessibilityAdjustableAction { direction in
            guard let value else { return }
            onChange(value + (direction == .increment ? 10 : -10))
        }
    }
}

private struct QuickPress: ButtonStyle {
    let corner: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(QuickGlass(corner: corner, style: .circular))
            .scaleEffect(configuration.isPressed && !MotionSettings.reducesMotion ? 0.95 : 1)
            .animation(.spring(duration: 0.28), value: configuration.isPressed)
    }
}

private struct QuickGlass: ViewModifier {
    let corner: CGFloat
    var style = RoundedCornerStyle.continuous
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: style)
        Group {
            if #available(macOS 26.0, *) {
                content.glassEffect(.regular.tint(.black.opacity(0.22)), in: shape)
            } else {
                content.background(.ultraThinMaterial, in: shape)
            }
        }
        .overlay { if contrast == .increased { shape.strokeBorder(.white.opacity(0.7), lineWidth: 1.5) } }
    }
}
