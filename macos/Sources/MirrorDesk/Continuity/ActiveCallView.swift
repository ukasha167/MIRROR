import AppKit
import SwiftUI

/// The panel of a call that the user took on the Mac: who, how long, Mute and Hang up.
struct ActiveCallView: View {
    let call: IncomingCallItem
    @ObservedObject var calls: MacCalls
    @Environment(\.colorSchemeContrast) private var contrast

    private var active: ActiveCall? { calls.active }

    var body: some View {
        HStack(spacing: 12) {
            CallAvatar(icon: call.icon).frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(call.caller).font(.headline).foregroundStyle(.primary).lineLimit(1)
                state.font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 6)
            if active?.isOver == false {
                HStack(spacing: 8) {
                    let isMuted = active?.isMuted == true
                    CallButton(symbol: isMuted ? "mic.slash.fill" : "mic.fill", name: isMuted ? words("Unmute") : words("Mute"), isOn: isMuted) {
                        calls.toggleMute()
                    }
                    CallButton(symbol: "phone.down.fill", name: words("Hang Up"), fill: .red) { calls.hangUp() }
                }
                .disabled(active?.phase == .ending)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.primary.opacity(contrast == .increased ? 0.45 : 0.14), lineWidth: contrast == .increased ? 1.5 : 0.75)
        )
    }

    @ViewBuilder private var state: some View {
        switch active?.phase {
        case .talking(let since): Text(since, style: .timer).monospacedDigit()
        case .connecting: Text(words("Connecting"))
        case .failed: Text(words("The call is on your phone. Talk there."))
        case .noMicrophone: Text(words("Allow the microphone for Mirror in System Settings, Privacy."))
        case .ending, nil: Text(words("Call ended"))
        }
    }
}

struct CallAvatar: View {
    let icon: Data

    var body: some View {
        if !icon.isEmpty, let image = NSImage(data: icon) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).frame(width: 38, height: 38).clipShape(Circle())
        } else {
            Circle().fill(Color.green).frame(width: 38, height: 38).overlay(
                Image(systemName: "phone.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
            )
        }
    }
}

struct CallButton: View {
    let symbol: String
    let name: String
    var fill: Color?
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(fill != nil ? Color.white : isOn ? Color.black : Color.primary)
                .frame(width: 38, height: 38)
                .background(fill ?? (isOn ? Color.white : Color.primary.opacity(0.12)), in: Circle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }
}
