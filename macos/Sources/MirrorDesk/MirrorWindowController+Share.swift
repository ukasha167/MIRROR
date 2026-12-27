import AppKit
import MirrorLink
import MirrorRenderer

/// Drags, the Recents shelf, and what the window says about a file that went to Download.
extension MirrorWindowController {
    func connectShare(_ center: ShareCenter) {
        guard drags == nil else { return }
        share = center
        let drags = WindowDrags(
            center, surface, display: { [weak self] in self?.session.followsPhone == true ? self?.displayID : nil },
            showsApp: { [weak self] in self?.takesDrops ?? false }, download: { [weak self] in self?.onDropFiles?($0) })
        self.drags = drags
        // Home, the toolbar and the edges: no app is there.
        chrome.onDropFiles = { [weak self] in self?.onDropFiles?($0) }
        pin(chip: chip)
        guard let button = chrome.toolbar.button(.shelf) as? TransferButton else { return }
        button.onMove = { [weak self] in self?.chrome.reveal.set(.transfer, $0) }
        button.follow(center.transfers)
    }

    private var takesDrops: Bool {
        guard status == .live || status == .weak, switcher?.isShown != true, screen.away == nil else { return false }
        return isMacHomeActive ? homeScene == .app : isDesk
    }

    private func pin(chip: SavedChip) {
        chrome.picture.addSubview(chip)
        NSLayoutConstraint.activate([
            chip.centerXAnchor.constraint(equalTo: chrome.picture.centerXAnchor),
            chip.bottomAnchor.constraint(equalTo: chrome.picture.bottomAnchor, constant: -28),
            chip.widthAnchor.constraint(lessThanOrEqualTo: chrome.picture.widthAnchor, constant: -24),
        ])
    }

    /// `name` in the phone's Download folder.
    func saved(_ name: String, mime: String?) {
        guard !closing, connect?.screen == nil else { return }
        let text = "\(DeskController.short(name)) is in Download"
        guard let mime, let share, share.isReady, let displayID, isDesk, session.followsPhone else { return chip.show(text, onChoice: nil) }
        chip.show(text) { [weak share] shares in
            share?.send([ShowSaved(display: UInt32(clamping: displayID), name: name, mime: mime, share: shares)])
        }
    }

    func pressPaste() {
        ScrcpyControlEncoder.tapKeycode(ScrcpyControlEncoder.AndroidKeyCode.paste.rawValue).forEach { session.sendControl($0) }
    }

    /// The recent files: in the drawer, or in a pop-up where the screen has no room beside the phone.
    func toggleShelf() {
        guard let share, connect?.screen == nil, let button = chrome.toolbar.button(.shelf) else { return }
        if drawer?.isOpen == true { return closeDrawer() }
        if shelfOfRecents?.isShown != true, openDrawer(share) { return }
        if shelfOfRecents == nil {
            let shelf = RecentShelf(share)
            shelf.onShown = { [weak self] in self?.chrome.reveal.set(.shelf, $0) }
            shelfOfRecents = shelf
        }
        shelfOfRecents?.toggle(from: button)
    }
}
