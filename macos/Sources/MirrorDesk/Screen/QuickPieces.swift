import MirrorLink
import MirrorRenderer
import SwiftUI

/// Glass changes the system's own colours on it, so these have fixed values.
extension Color {
    static let quickBlue = Color(red: 0.04, green: 0.52, blue: 1)
    static let quickIndigo = Color(red: 0.35, green: 0.34, blue: 0.84)
    static let quickSun = Color(red: 1, green: 0.78, blue: 0.2)
    static let quickSpeaker = Color(red: 0.3, green: 0.73, blue: 0.93)
}

/// Wi-Fi and Bluetooth in one square piece. A disc is blue while it is on.
struct QuickConnections: View {
    @ObservedObject var model: QuickSettingsModel
    let layout: QuickSettingsLayout

    var body: some View {
        let inset = 14 * layout.scale
        VStack(alignment: .leading, spacing: inset) {
            row(words("Wi-Fi"), model.wifi, .wifi) { Image(systemName: "wifi") }
            row(words("Bluetooth"), model.bluetooth, .bluetooth) {
                BluetoothMark().stroke(style: StrokeStyle(lineWidth: 2 * layout.scale, lineCap: .round, lineJoin: .round))
                    .frame(width: 13 * layout.scale, height: 22 * layout.scale)
            }
        }
        .padding([.vertical, .leading], inset)
            .padding(.trailing, 6 * layout.scale)
        .frame(width: layout.double, height: layout.double, alignment: .leading)
        .modifier(QuickGlass(shape: RoundedRectangle(cornerRadius: layout.corner, style: .continuous)))
    }

    private func row(_ name: String, _ state: Bool?, _ control: QuickControl, @ViewBuilder sign: () -> some View) -> some View {
        let disc = 56 * layout.scale
        let stateName = model.name(of: state)
        return Button { model.toggle(control) } label: {
            HStack(spacing: 7 * layout.scale) {
                sign()
                    .font(.system(size: 23 * layout.scale, weight: .semibold))
                    .frame(width: disc, height: disc)
                    .background(state == true ? AnyShapeStyle(Color.quickBlue) : AnyShapeStyle(.white.opacity(0.2)), in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.system(size: 12.5 * layout.scale, weight: .semibold))
                    Text(stateName).font(.system(size: 12 * layout.scale)).opacity(0.7)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(QuickPress())
        .animation(.easeOut(duration: 0.18), value: state)
        .quickState(name, state, stateName) { model.toggle(control) }
    }
}

/// One cell, round. The whole piece turns white while it is on.
struct QuickCircle: View {
    let name: String
    let symbol: String
    var state: Bool? = false
    var stateName = ""
    let layout: QuickSettingsLayout
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 27 * layout.scale, weight: .medium)).contentTransition(.symbolEffect(.replace))
                .foregroundStyle(state == true ? Color.quickBlue : .white)
                .frame(width: layout.cell, height: layout.cell)
                .modifier(QuickGlass(shape: Circle(), isOn: state == true))
                .contentShape(Circle())
        }
        .buttonStyle(QuickPress())
        .quickState(name, state, stateName, action)
    }
}

/// Two cells wide, with a name.
struct QuickPill: View {
    let name: String
    let symbol: String
    let tint: Color
    let state: Bool?
    let stateName: String
    let layout: QuickSettingsLayout
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Image(systemName: symbol).font(.system(size: 27 * layout.scale, weight: .medium))
                    .foregroundStyle(state == true ? tint : .white)
                    .frame(width: 64 * layout.scale)
                Text(name).font(.system(size: 14.5 * layout.scale, weight: .regular))
                    .foregroundStyle(state == true ? .black : .white)
                    .lineLimit(2).minimumScaleFactor(0.75).multilineTextAlignment(.leading)
                Spacer(minLength: 10 * layout.scale)
            }
            .frame(width: layout.double, height: layout.cell)
            .modifier(QuickGlass(shape: Capsule(style: .continuous), isOn: state == true))
            .contentShape(Capsule())
        }
        .buttonStyle(QuickPress())
        .quickState(name, state, stateName, action)
    }
}

/// What plays on the phone, in a square piece.
struct QuickMusic: View {
    let item: NowPlayingItem?
    let layout: QuickSettingsLayout
    let onCommand: (MediaAction) -> Void

    var body: some View {
        let unit = layout.scale
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                CoverView(data: item?.artwork ?? Data(), side: 54 * unit, corner: 11 * unit)
                Spacer(minLength: 0)
                Image(systemName: "waveform").font(.system(size: 17 * unit, weight: .medium))
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: item?.isPlaying == true && !MotionSettings.reducesMotion)
                    .frame(width: 40 * unit, height: 40 * unit)
                    .background(.white.opacity(0.14), in: Circle())
                    .opacity(item?.isPlaying == true ? 1 : 0.45)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            Text(item?.title ?? words("Not Playing")).font(.system(size: 14 * unit, weight: .semibold)).lineLimit(1)
            if let item {
                Text(item.artist.isEmpty ? item.appLabel : item.artist).font(.system(size: 13 * unit)).opacity(0.7).lineLimit(1)
            }
            Spacer(minLength: 0)
            MediaButtons(isPlaying: item?.isPlaying == true, size: 17 * unit, spacing: 9 * unit, onCommand: onCommand)
                .frame(maxWidth: .infinity)
                .disabled(item == nil)
                .opacity(item == nil ? 0.5 : 1)
        }
        .padding(EdgeInsets(top: 14 * unit, leading: 15 * unit, bottom: 9 * unit, trailing: 14 * unit))
        .frame(width: layout.double, height: layout.double)
        .modifier(QuickGlass(shape: RoundedRectangle(cornerRadius: layout.corner, style: .continuous)))
    }
}

/// The phone's signals and battery over the pieces.
struct QuickStatus: View {
    let status: PhoneStatus?
    let layout: QuickSettingsLayout

    var body: some View {
        HStack(spacing: 6 * layout.scale) {
            if let status {
                if status.mobile <= 4 { Image(systemName: "cellularbars", variableValue: Double(status.mobile) / 4) }
                if status.wifi <= 4 { Image(systemName: "wifi", variableValue: Double(status.wifi) / 4) }
                Spacer()
                if status.battery <= 100 {
                    Text("\(status.battery)%")
                    Image(systemName: Self.battery(status)).font(.system(size: 19 * layout.scale))
                }
            }
        }
        .font(.system(size: 15.5 * layout.scale, weight: .medium))
        .padding(.horizontal, 6 * layout.scale)
        .frame(width: layout.side, height: layout.statusHeight, alignment: .top)
        .accessibilityHidden(true)
    }

    private static func battery(_ status: PhoneStatus) -> String {
        if status.charging { return "battery.100percent.bolt" }
        return switch status.battery {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

private extension View {
    /// The parts that are the same for each switch. Nil: this phone has none.
    func quickState(_ name: String, _ state: Bool?, _ stateName: String, _ action: @escaping () -> Void) -> some View {
        disabled(state == nil)
            .opacity(state == nil ? 0.5 : 1)
            .help(name)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(stateName)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }
}
