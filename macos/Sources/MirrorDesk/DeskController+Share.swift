import AppKit
import Combine
import MirrorLink

/// Drags, copies and files over the link, and the one list of what moves.
extension DeskController {
    func followTransfers() {
        // The menu bar shows the numbers.
        transfers.$jobs.removeDuplicates().sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &outlets)
        // The phone's notice needs no more than one change a second, and none for what is over in a moment.
        let notice = PhoneNotice { [weak self] in self?.share.send([$0]) }
        transfers.$jobs.sink { [weak self] _ in Task { @MainActor in notice.show(self?.transfers.whole) } }.store(in: &outlets)
        $transferWaits.dropFirst().sink { [weak self] in self?.queueWaits($0) }.store(in: &outlets)
        share.onReady = { [weak self] in self?.clipboardChanged() }
        share.onClipboard = { [weak self] in self?.linkClipboard.received($0) }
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

    /// The queue of dropped files is one job.
    private static let queue = UUID()

    func note(_ event: FileDropQueue.Event) {
        switch event {
        case .progress(let status):
            var job = TransferCenter.Job(id: Self.queue, name: Self.short(status.fileName), toPhone: true, done: status.sent, total: status.total)
            (job.waits, job.more) = (transferWaits, status.queued)
            transfers.update(job)
        case .finished(_, let remote):
            transfers.end(Self.queue)
            let name = (remote as NSString).lastPathComponent
            dropWindow?.saved(name, mime: (name as NSString).pathExtension.isEmpty ? nil : ShareOffer.mime(of: URL(fileURLWithPath: name)))
        case .failed, .stopped, .idle: transfers.end(Self.queue)
        }
    }

    private func queueWaits(_ waits: Bool) {
        guard var job = transfers.jobs.first(where: { $0.id == Self.queue }) else { return }
        job.waits = waits
        transfers.update(job)
    }
}
