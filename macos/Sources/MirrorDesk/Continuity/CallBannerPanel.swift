import AppKit
import MirrorLink
import MirrorRenderer
import SwiftUI

/// Floating macOS 27 Liquid Glass incoming call banner positioned at the top-right corner.
/// Offers Answer, Silence and Decline, and then stays for the call that the user took here.
@MainActor
final class CallBannerPanel: NSPanel {
    private static let corner: CGFloat = 28
    private static let width: CGFloat = 372
    private static let margin: CGFloat = 14

    var onAction: ((String, CallAction) -> Void)?
    var onAnswer: ((IncomingCallItem) -> Void)?
    private var currentKey: String?

    init() {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: Self.width, height: 86),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }

    func show(_ call: IncomingCallItem) {
        present(call.key, CallBannerView(
            call: call,
            onAnswer: { [weak self] in self?.onAnswer?(call) },
            onSilence: { [weak self] in self?.onAction?(call.key, .silence) },
            onDecline: { [weak self] in self?.onAction?(call.key, .decline) }
        ))
    }

    func show(_ call: IncomingCallItem, in calls: MacCalls) { present(call.key, ActiveCallView(call: call, calls: calls)) }

    private func present(_ key: String, _ view: some View) {
        let isNew = currentKey == nil
        currentKey = key
        let host = NSHostingView(rootView: view)
        host.safeAreaRegions = []
        let wrapped = Self.wrapGlass(host)
        contentView = wrapped
        wrapped.layoutSubtreeIfNeeded()
        let size = CGSize(width: Self.width, height: max(84, wrapped.fittingSize.height))
        let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let target = CGRect(
            x: (screen.maxX - size.width - Self.margin).rounded(),
            y: (screen.maxY - size.height - Self.margin).rounded(),
            width: size.width,
            height: size.height
        )
        // From the ringing call to the taken one the panel stays where it is.
        guard isNew else { return setFrame(target, display: true) }
        let start = MotionSettings.reducesMotion ? target : target.offsetBy(dx: 18, dy: 0)
        setFrame(start, display: true)
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
            animator().setFrame(target, display: true)
        }
    }

    func hide() {
        guard currentKey != nil else { return }
        currentKey = nil
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { if self?.currentKey == nil { self?.orderOut(nil) } }
        }
    }

    override func cancelOperation(_ sender: Any?) {
        if let key = currentKey { onAction?(key, .silence) }
    }

    private static func wrapGlass(_ content: NSView) -> NSView {
        content.translatesAutoresizingMaskIntoConstraints = false
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = corner
            glass.contentView = content
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .hudWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = corner
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true
        blur.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: blur.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
            content.topAnchor.constraint(equalTo: blur.topAnchor),
            content.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
        ])
        return blur
    }
}

struct CallBannerView: View {
    let call: IncomingCallItem
    let onAnswer: () -> Void
    let onSilence: () -> Void
    let onDecline: () -> Void
    @State private var pulse = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 12) {
            avatar
            VStack(alignment: .leading, spacing: 2) {
                Text(call.caller)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(call.subtitle.isEmpty ? words("Incoming call") : call.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 6)
            HStack(spacing: 8) {
                CallButton(symbol: "bell.slash.fill", name: words("Silence"), action: onSilence)
                CallButton(symbol: "phone.down.fill", name: words("Decline"), fill: .red, action: onDecline)
                CallButton(symbol: "phone.fill", name: words("Answer"), fill: .green, action: onAnswer)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(contrast == .increased ? 0.45 : 0.14),
                    lineWidth: contrast == .increased ? 1.5 : 0.75
                )
        )
        .onAppear {
            guard !MotionSettings.reducesMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }

    private var avatar: some View {
        ZStack {
            Circle()
                .fill(Color.green.opacity(pulse ? 0.28 : 0.14))
                .frame(width: 46, height: 46)
                .scaleEffect(pulse ? 1.08 : 1.0)
            CallAvatar(icon: call.icon)
        }
    }
}
