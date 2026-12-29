import AppKit
import Combine
import SwiftUI

/// The song that plays on the phone, in the menu bar. It comes from the phone's player itself. A click shows its buttons.
@MainActor
final class SongItem: NSObject {
    private static let longest = 24

    private let continuity: ContinuityCenter
    private(set) var item: NSStatusItem?
    private var sheet: GlassSheet?
    private var watcher: AnyCancellable?

    init(continuity: ContinuityCenter) {
        self.continuity = continuity
        super.init()
        let preferences = continuity.preferences
        // They publish before they change, so read them one turn later.
        watcher = continuity.$nowPlaying.map { _ in }
            .merge(with: preferences.$liveUpdatesEnabled.map { _ in }, preferences.$nowPlayingEnabled.map { _ in })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.update() } }
    }

    func stop() {
        watcher = nil
        remove()
    }

    private func update() {
        let isWanted = continuity.preferences.liveUpdatesEnabled && continuity.preferences.nowPlayingEnabled
        // A pause under the open sheet must not take the sheet away.
        guard isWanted, let song = continuity.nowPlaying, song.isPlaying || sheet != nil else { return remove() }
        let item = self.item ?? make()
        self.item = item
        item.button?.title = " " + Self.short(song.title)
        item.button?.toolTip = "\(song.title), \(song.subtitle)"
        item.button?.setAccessibilityLabel("\(song.appLabel), \(song.title), \(song.subtitle)")
    }

    static func short(_ title: String) -> String {
        title.count <= longest ? title : title.prefix(longest - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    private func make() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.font = .systemFont(ofSize: 12, weight: .medium)
        item.button?.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(toggle)
        return item
    }

    private func remove() {
        sheet?.close()
        if let item { NSStatusBar.system.removeStatusItem(item) }
        item = nil
    }

    @objc private func toggle() {
        if let sheet { return sheet.close() }
        guard let button = item?.button else { return }
        let sheet = GlassSheet(NSHostingController(rootView: SongSheet(continuity: continuity)))
        sheet.onClose = { [weak self] in
            self?.sheet = nil
            self?.update()
        }
        self.sheet = sheet
        sheet.show(under: button)
    }
}

private struct SongSheet: View {
    @ObservedObject var continuity: ContinuityCenter

    var body: some View {
        Group {
            if let song = continuity.nowPlaying { NowPlayingCard(item: song, onCommand: { continuity.sendMedia($0) }, onSeek: { continuity.seekMedia(to: $0) }) }
        }
        .padding(12)
        .frame(width: MenuPanel.width)
    }
}
