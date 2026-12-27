import AppKit
import MirrorLink
import MirrorRenderer
import UniformTypeIdentifiers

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
        chrome.onDropFiles = { [weak self] in
            self?.showDrop($0, at: $1)
            self?.onDropFiles?($0)
        }
        surface.onDropped = { [weak self] in self?.showDrop($0, at: $1) }
        surface.onDragOver = { [weak self] in self?.chrome.lift.set(.picture, $0) }
        drags.onTaken = { [weak self] in self?.dropRing?.taken() }
        chrome.lift.onChange = { [weak self] in self?.shadow?.lift($0) }
        pin(chip: chip)
        guard let button = chrome.toolbar.button(.shelf) as? TransferButton else { return }
        button.onMove = { [weak self] in self?.chrome.reveal.set(.transfer, $0) }
        button.follow(center.transfers)
    }

    /// A copy is on both sides. Nobody has to see that in a covered window.
    func copied(_ kind: CopyChip.Kind) {
        guard isMain, !closing, connect?.screen == nil, window.isVisible, !isCovered(), !chrome.isFullScreen else { return }
        chrome.reveal.set(.copy, true)
        chrome.toolbar.showCopy(kind) { [weak self] in self?.chrome.reveal.set(.copy, false) }
    }

    /// The icon of what was dropped shrinks into that point and becomes a ring. `point` is in the window.
    private func showDrop(_ files: [URL], at point: CGPoint) {
        guard let share, connect?.screen == nil else { return }
        let ring = DropRing(files, share.transfers, moves: !surface.reducesMotion())
        ring.show(in: chrome.picture, at: chrome.picture.convert(point, from: nil))
        dropRing = ring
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
        let ending = (name as NSString).pathExtension
        let type = mime.flatMap { UTType(mimeType: $0) } ?? (ending.isEmpty ? .folder : UTType(filenameExtension: ending)) ?? .data
        guard let share, share.isReady, let displayID, isDesk, session.followsPhone else { return chip.show(file: name, type: type, onChoice: nil) }
        let display = UInt32(clamping: displayID)
        chip.show(file: name, type: type, onChoice: { [weak self, weak share] choice in
            switch choice {
            case .open, .share: share?.send([ShowSaved(display: display, name: name, mime: mime ?? "", share: choice == .share)])
            case .folder:
                Task { do { try await share?.showDownloads(on: display) } catch { self?.failed(Advice(error).text) } }
            }
        }, canOpen: mime != nil)
    }

    /// Something that the user asked for did not happen. `text` says what to do.
    func failed(_ text: String) {
        guard !closing, connect?.screen == nil else { return }
        chip.show(problem: text)
    }

    func pressPaste() {
        ScrcpyControlEncoder.tapKeycode(ScrcpyControlEncoder.AndroidKeyCode.paste.rawValue).forEach { session.sendControl($0) }
    }

    /// The recent files: in the drawer, or in a pop-up where the screen has no room beside the phone.
    func toggleShelf() {
        guard let share, connect?.screen == nil, let button = chrome.toolbar.button(.shelf) else { return }
        closeQuickSettings()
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
