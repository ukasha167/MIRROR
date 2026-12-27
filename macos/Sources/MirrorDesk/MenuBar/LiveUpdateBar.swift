import AppKit
import Combine
import SwiftUI

/// Displays Android Live Updates (deliveries, rides, timers) as compact pills in the Mac menu bar,
/// matching iPhone Live Activities on macOS 27. Clicking a pill opens a Liquid Glass detail sheet.
@MainActor
final class LiveUpdateBar: NSObject {
    private static let maxPills = 2

    private let continuity: ContinuityCenter
    private let onOpen: (LiveUpdateItem) -> Void
    private(set) var items: [String: NSStatusItem] = [:]
    private var order: [String] = []
    private var openSheet: (key: String, sheet: GlassSheet)?
    private var timer: Timer?
    private var watchers: [AnyCancellable] = []

    init(continuity: ContinuityCenter, onOpen: @escaping (LiveUpdateItem) -> Void) {
        self.continuity = continuity
        self.onOpen = onOpen
        super.init()
        // Both publish before they change, so read them one turn later.
        continuity.$liveUpdates.map { _ in }
            .merge(with: continuity.preferences.$liveUpdatesEnabled.map { _ in }, continuity.calls.$active.map { _ in })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.sync() } }.store(in: &watchers)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        openSheet?.sheet.close()
        openSheet = nil
        for item in items.values { NSStatusBar.system.removeStatusItem(item) }
        items.removeAll()
        order.removeAll()
    }

    private func sync() {
        let active: [LiveUpdateItem] = continuity.preferences.liveUpdatesEnabled
            // The panel shows the call that the user has on the Mac.
            ? Array(continuity.liveUpdates.filter { !$0.isCall || continuity.calls.active?.call.app != $0.app }.prefix(Self.maxPills))
            : []
        let activeKeys = Set(active.map(\.key))

        for key in order where !activeKeys.contains(key) {
            if let status = items.removeValue(forKey: key) {
                NSStatusBar.system.removeStatusItem(status)
            }
            if openSheet?.key == key {
                openSheet?.sheet.close()
                openSheet = nil
            }
        }

        order = active.map(\.key)
        for update in active {
            let status = items[update.key] ?? makeStatusItem(for: update.key)
            items[update.key] = status
            render(update, into: status)
        }

        let needsTicker = active.contains { $0.chronometerEnd != nil }
        if needsTicker && timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.refreshText() }
            }
        } else if !needsTicker {
            timer?.invalidate()
            timer = nil
        }
    }

    private func refreshText() {
        for update in continuity.liveUpdates {
            if let status = items[update.key] { render(update, into: status) }
        }
    }

    private func makeStatusItem(for key: String) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(clicked(_:))
        item.button?.identifier = NSUserInterfaceItemIdentifier(key)
        item.button?.imagePosition = .imageLeading
        return item
    }

    private func render(_ update: LiveUpdateItem, into status: NSStatusItem) {
        guard let button = status.button else { return }
        let pill = update.pillText()
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        button.attributedTitle = NSAttributedString(string: " \(pill)", attributes: [.font: font])
        if let progress = update.progress {
            button.image = StatusItem.ring(percent: progress, waits: false, side: 16)
        } else {
            let symbol = update.isCall ? "phone.fill" : update.chronometerEnd != nil ? "timer" : "bolt.horizontal.circle.fill"
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: update.title)
        }
        button.toolTip = "\(update.appLabel): \(update.title)"
        button.setAccessibilityLabel("\(update.appLabel), \(update.title), \(pill)")
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        guard let key = sender.identifier?.rawValue,
              let update = continuity.liveUpdates.first(where: { $0.key == key }) else { return }
        if openSheet?.key == key {
            openSheet?.sheet.close()
            openSheet = nil
            return
        }
        openSheet?.sheet.close()
        let controller = NSHostingController(rootView: LiveUpdateDetailView(
            update: update,
            onAction: { [weak self] index in self?.continuity.invokeAction(key: key, index: index) },
            onOpen: { [weak self] in
                self?.openSheet?.sheet.close()
                self?.onOpen(update)
            },
            onTalk: { [weak self] in
                self?.openSheet?.sheet.close()
                self?.continuity.talkHere(update)
            }
        ))
        let sheet = GlassSheet(controller)
        sheet.onClose = { [weak self] in if self?.openSheet?.key == key { self?.openSheet = nil } }
        openSheet = (key, sheet)
        sheet.show(under: sender)
    }
}

private struct LiveUpdateDetailView: View {
    let update: LiveUpdateItem
    let onAction: (Int) -> Void
    let onOpen: () -> Void
    let onTalk: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    private var tint: Color {
        guard update.accentColor != 0 else { return .accentColor }
        let r = Double((update.accentColor >> 16) & 0xff) / 255.0
        let g = Double((update.accentColor >> 8) & 0xff) / 255.0
        let b = Double(update.accentColor & 0xff) / 255.0
        return Color(red: r, green: g, blue: b)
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
                Text(update.pillText())
                    .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(tint)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(tint.opacity(0.16), in: Capsule())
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

            HStack(spacing: 8) {
                ForEach(Array(update.actions.enumerated()), id: \.offset) { index, label in
                    Button(label) { onAction(index) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                Spacer()
                Button(update.isCall ? words("Talk on This Mac") : words("Open in Mirror"), action: update.isCall ? onTalk : onOpen)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
            }
        }
        .padding(18)
        .frame(width: 312)
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(Color.primary.opacity(contrast == .increased ? 0.4 : 0), lineWidth: 1.5)
        )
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
