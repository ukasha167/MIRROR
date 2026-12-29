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
        let controller = NSHostingController(rootView: LiveUpdateSheet(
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
