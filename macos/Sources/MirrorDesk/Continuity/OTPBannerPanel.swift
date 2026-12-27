import AppKit
import MirrorRenderer
import SwiftUI

/// Floating macOS 27 Liquid Glass one-time code helper pill for instant 2FA copy.
@MainActor
final class OTPBannerPanel: NSPanel {
    private static let corner: CGFloat = 24
    private static let width: CGFloat = 316
    private static let margin: CGFloat = 14

    var onCopy: ((OTPEvent) -> Void)?
    var onDismiss: (() -> Void)?
    private var currentId: UUID?

    init() {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: Self.width, height: 72),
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

    func show(_ event: OTPEvent, belowCallBanner: Bool) {
        guard currentId != event.id else { return }
        currentId = event.id
        let view = OTPBannerView(
            event: event,
            onCopy: { [weak self] in
                self?.onCopy?(event)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
                    if self?.currentId == event.id { self?.onDismiss?() }
                }
            },
            onDismiss: { [weak self] in self?.onDismiss?() }
        )
        let host = NSHostingView(rootView: view)
        host.safeAreaRegions = []
        let wrapped = Self.wrapGlass(host)
        contentView = wrapped
        wrapped.layoutSubtreeIfNeeded()
        let size = CGSize(width: Self.width, height: max(70, wrapped.fittingSize.height))
        let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let topOffset: CGFloat = belowCallBanner ? 104 : Self.margin
        let target = CGRect(
            x: (screen.maxX - size.width - Self.margin).rounded(),
            y: (screen.maxY - size.height - topOffset).rounded(),
            width: size.width,
            height: size.height
        )
        let start = MotionSettings.reducesMotion ? target : target.offsetBy(dx: 0, dy: 10)
        setFrame(start, display: true)
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
            animator().setFrame(target, display: true)
        }
    }

    func hide() {
        guard currentId != nil else { return }
        currentId = nil
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.orderOut(nil) }
        }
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

private struct OTPBannerView: View {
    let event: OTPEvent
    let onCopy: () -> Void
    let onDismiss: () -> Void
    @State private var copied = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.18)).frame(width: 36, height: 36)
                Image(systemName: "key.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(event.service ?? words("One-Time Code"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(OTPPanelCard.grouped(event.code))
                    .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.primary)
            }
            Spacer(minLength: 4)
            Button {
                onCopy()
                copied = true
            } label: {
                Text(copied ? words("Copied") : words("Copy"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(copied ? Color.green : Color.accentColor, in: Capsule())
            }
            .buttonStyle(.plain)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(Color.primary.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(words("Close"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(contrast == .increased ? 0.45 : 0.14),
                    lineWidth: contrast == .increased ? 1.5 : 0.75
                )
        )
    }
}
