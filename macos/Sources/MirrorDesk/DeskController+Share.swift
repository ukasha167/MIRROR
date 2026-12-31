import AppKit
import Combine
import MirrorLink

/// Drags, copies and files over the link, and the one list of what moves.
extension DeskController {
    func followTransfers() {
        files.onAdd = { [transfers] in transfers.update($0.map(Self.job)) }
        files.onProgress = { [weak self] in self?.moved($0.id, $1, $2) }
        files.onEnd = { [transfers] in transfers.end($0.id, isThere: $1) }
        // The menu bar shows the numbers.
        transfers.$whole.removeDuplicates().sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &outlets)
        // The phone's notice needs no more than one change a second, and none for what is over in a moment.
        let notice = PhoneNotice { [weak self] in self?.share.send([$0]) }
        transfers.$whole.sink { whole in MainActor.assumeIsolated { notice.show(whole) } }.store(in: &outlets)
        share.onReady = { [weak self] in
            // Alone, because an older helper refuses it.
            self?.share.send([AboutMac(name: PhoneGifts.macName)])
            self?.clipboardChanged()
            self?.continuity.connected()
        }
        share.onLost = { [weak self] in self?.continuity.disconnected() }
        share.onClipboard = { [weak self] in self?.linkClipboard.received($0) }
        let gifts = PhoneGifts(share)
        share.onGift = { items in Task { await gifts.received(items) } }
        share.onContinuity = { [weak self] in self?.continuity.received($0) }
        continuity.send = { [weak self] in self?.share.send($0) }
        continuity.onStateChange = { [weak self] in self?.objectWillChange.send() }
        linkClipboard.onCopied = { [weak self] kind in self?.windows.values.forEach { $0.copied(kind) } }
    }

    /// The link came, or the user turned the clipboard on or off.
    func clipboardChanged() {
        if clipboardEnabled { linkClipboard.start() } else { linkClipboard.stop() }
        guard share.isReady else { return clipboardEnabled ? startClipboardIfNeeded() : stopClipboard() }
        stopClipboard()
        // Also tells the phone which connection to answer.
        share.send([WatchClipboard(on: clipboardEnabled)])
    }

    /// Command-V in a window, where the keyboard cannot type the copy: the newest one, whatever it is. False: the window pastes text by itself.
    func paste(into window: MirrorWindowController) -> Bool {
        guard share.isReady, clipboardEnabled, window.session.followsPhone else { return false }
        // It goes another way than the key, which must not come first.
        let isNew = linkClipboard.sync(isPaste: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + (isNew ? 0.25 : 0)) { [weak window] in window?.pressPaste() }
        return true
    }

    /// A folder's size is known when it is its turn.
    private static func job(_ item: FileDropQueue.Item) -> TransferCenter.Job {
        let size = (try? item.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return .init(id: item.id, name: item.url.lastPathComponent, toPhone: true, total: Int64(size), place: item.url)
    }

    func note(_ event: FileDropQueue.Event) {
        switch event {
        case .finished(_, let remote):
            let name = (remote as NSString).lastPathComponent
            dropWindow?.saved(name, mime: (name as NSString).pathExtension.isEmpty ? nil : ShareOffer.mime(of: URL(fileURLWithPath: name)))
        case .failed(let name, let message): dropWindow?.failed(words("\(Self.short(name)) was not sent. \(message)"))
        case .progress, .stopped, .idle: break
        }
    }

    private func moved(_ id: UUID, _ sent: Int64, _ total: Int64) {
        guard var job = transfers.jobs.first(where: { $0.id == id }) else { return }
        (job.done, job.total, job.waits) = (sent, total, job.place.map(waiting.contains) ?? false)
        transfers.update(job)
    }

    /// The phone is out of reach for this file, or back.
    func waits(_ waits: Bool, _ item: URL) {
        guard waits ? waiting.insert(item).inserted : waiting.remove(item) != nil else { return }
        if transferWaits == waiting.isEmpty { transferWaits.toggle() }
        // The same file may be in the list twice. Only the one that moves has a size and a start.
        guard var job = transfers.jobs.first(where: { $0.toPhone && $0.place == item }) else { return }
        job.waits = waits
        transfers.update(job)
    }
}
