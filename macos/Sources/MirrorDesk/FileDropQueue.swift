import Foundation
import MirrorLink

/// Sends dropped files to the phone, up to `most` at once, and reports progress for the menu bar.
@MainActor
public final class FileDropQueue {
    public struct Status: Equatable, Sendable {
        public var fileName: String
        public var sent: Int64
        public var total: Int64
        /// Files still waiting after this one.
        public var queued: Int

        public var fraction: Double { total > 0 ? Double(sent) / Double(total) : 1 }
    }

    public enum Event: Equatable, Sendable {
        case progress(Status)
        case finished(fileName: String, remotePath: String)
        case failed(fileName: String, message: String)
        /// The user stopped it.
        case stopped(fileName: String)
        case idle
    }

    /// One dropped file or folder.
    public struct Item: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public let url: URL
    }

    /// Bytes sent and in all. False: stop.
    public typealias Progress = @Sendable (_ sent: Int64, _ total: Int64) -> Bool

    public var onEvent: ((Event) -> Void)?
    /// New files, which wait for their turn.
    public var onAdd: (([Item]) -> Void)?
    /// Bytes sent and in all, of one of the files.
    public var onProgress: ((Item, Int64, Int64) -> Void)?
    /// A file left the queue. True: it is on the phone.
    public var onEnd: ((Item, Bool) -> Void)?
    /// Called before the one automatic retry of a failed file, so the owner can look for the
    /// phone on another transport.
    public var onRetry: (() -> Void)?
    /// Unblocks the push thread at once (closes its socket), for Stop and transport switches.
    public var onAbort: (() -> Void)?
    /// The user stopped `url`; the owner deletes its unfinished copy on the phone.
    public var onDiscard: ((URL) -> Void)?
    public var retryDelay: TimeInterval = 3
    /// How many move at the same time. Asked again each time that one could start.
    public var most: () -> Int = { 1 }

    /// One push of one file.
    private final class Run {
        let item: Item
        let cancel = CancelFlag()
        var task: Task<Void, Never>?
        /// Bytes done when this attempt's first progress report came in.
        var start: Int64?
        /// It should start again on a new transport (USB plugged in).
        var restarts = false
        /// Ended or stopped. A report of progress can reach the main actor later than that.
        var isOver = false

        init(_ item: Item) { self.item = item }
    }

    private let push: @Sendable (URL, @escaping Progress) async throws -> String
    private var pending: [Item] = []
    private var runs: [Run] = []
    /// Failed, and tried again in `retryDelay`.
    private var delayed: [Item] = []
    /// Files that already used their retry. A file leaves when an attempt moves it forward, since a resumed push that
    /// keeps progressing is worth another try.
    private var retried: Set<UUID> = []

    /// The file that moves for the longest time.
    public var current: Item? { runs.first?.item }

    /// `push` runs off the main thread; tests pass a fake.
    public init(push: @escaping @Sendable (URL, @escaping Progress) async throws -> String) {
        self.push = push
    }

    public func enqueue(_ urls: [URL]) {
        let items = urls.map(Item.init)
        pending += items
        onAdd?(items)
        fill()
    }

    /// Stops the files that move (adbd drops the partial copies) and clears the queue.
    public func cancelAll() {
        let waiting = delayed + pending
        guard !waiting.isEmpty || !runs.isEmpty else { return }
        (delayed, pending) = ([], [])
        waiting.forEach { onEnd?($0, false) }
        for run in runs {
            run.restarts = false
            run.cancel.set()
            run.task?.cancel()
        }
        onAbort?()
        // Report the stop now. The push thread may take seconds to notice on a slow link,
        // and the menu kept showing "Sending" until it did (hand test).
        for run in runs where !run.isOver {
            run.isOver = true
            onEvent?(.stopped(fileName: run.item.url.lastPathComponent))
            onEnd?(run.item, false)
        }
        if runs.isEmpty { onEvent?(.idle) }
    }

    /// Whether a file is in flight.
    public var isSending: Bool { !runs.isEmpty }

    /// Stops what is in flight and sends it again from the start. The push reads its target
    /// when it starts, so the new copy goes over whatever transport is current then. adbd
    /// drops the partial copy of the first attempt.
    public func restartCurrent() {
        guard !runs.isEmpty else { return }
        for run in runs where !run.isOver {
            run.restarts = true
            run.cancel.set()
        }
        onAbort?()
    }

    private nonisolated static func result(_ work: () async throws -> String) async -> Result<String, any Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    /// A transfer over the link has tried again by itself, for minutes.
    private static func mayRetry(_ error: any Error) -> Bool {
        !(error is LinkFailure || error is FileTransferFailure || error is TransferTarget.FolderNeedsLink)
    }

    private static func describe(_ error: any Error) -> String {
        guard let error = error as? any LocalizedError, let words = error.errorDescription else { return "\(error)" }
        return [words, error.recoverySuggestion].compactMap(\.self).joined(separator: " ")
    }

    /// Starts files until enough of them move.
    private func fill() {
        while runs.count < max(1, most()) {
            // The phone knows a transfer by the file's path, so the same one twice has to wait for itself.
            guard let index = pending.firstIndex(where: { next in !runs.contains { $0.item.url == next.url } }) else { break }
            start(pending.remove(at: index))
        }
        if runs.isEmpty, delayed.isEmpty { onEvent?(.idle) }
    }

    private func start(_ item: Item) {
        let run = Run(item)
        runs.append(run)
        let (url, push, cancel) = (item.url, self.push, run.cancel)
        // Progress fires per 64 KiB chunk; forward about 20 updates a second at most.
        let throttle = ProgressThrottle(interval: 0.05)
        run.task = Task.detached { [weak self] in
            let result = await Self.result {
                try await push(url) { sent, total in
                    if throttle.shouldFire(done: sent >= total) {
                        Task { @MainActor in self?.moved(item.id, sent, total) }
                    }
                    return !cancel.isSet
                }
            }
            await self?.ended(item.id, result)
        }
    }

    private func moved(_ id: UUID, _ sent: Int64, _ total: Int64) {
        guard let run = runs.first(where: { $0.item.id == id }), !run.isOver else { return }
        if let start = run.start {
            if sent > start { retried.remove(id) }
        } else {
            run.start = sent
        }
        onProgress?(run.item, sent, total)
        onEvent?(.progress(Status(fileName: run.item.url.lastPathComponent, sent: sent, total: total, queued: pending.count)))
    }

    private func ended(_ id: UUID, _ result: Result<String, any Error>) {
        guard let index = runs.firstIndex(where: { $0.item.id == id }) else { return }
        let run = runs.remove(at: index), item = run.item, name = item.url.lastPathComponent
        let wasStopped = run.isOver
        run.isOver = true
        switch result {
        case .success where wasStopped: break
        case .success(let remote):
            retried.remove(id)
            onEvent?(.finished(fileName: name, remotePath: remote))
            onEnd?(item, true)
        case .failure where run.restarts:
            // The old transport died mid-write (cable pulled): send again on the new one.
            pending.insert(item, at: 0)
        case .failure where run.cancel.isSet:
            // Stopped by the user (already reported), possibly mid-write.
            onDiscard?(item.url)
        case .failure(let error) where !retried.contains(id) && Self.mayRetry(error):
            // Most failures mid-file are a lost transport (cable pulled, Wi-Fi dropped).
            // Try once more after the controller has had time to find the phone again.
            retried.insert(id)
            onRetry?()
            delayed.append(item)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(self.retryDelay * 1_000_000_000))
                // The user may have stopped it meanwhile.
                guard let index = self.delayed.firstIndex(of: item) else { return }
                self.pending.insert(self.delayed.remove(at: index), at: 0)
                self.fill()
            }
        case .failure(let error):
            retried.remove(id)
            onEvent?(.failed(fileName: name, message: Self.describe(error)))
            onEnd?(item, false)
        }
        fill()
    }
}

final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

/// Lets through one progress update per `interval` seconds, plus the final one.
final class ProgressThrottle: @unchecked Sendable {
    private let interval: TimeInterval
    private var last = Date.distantPast
    private let lock = NSLock()

    init(interval: TimeInterval) { self.interval = interval }

    func shouldFire(done: Bool) -> Bool {
        lock.withLock {
            let now = Date()
            guard done || now.timeIntervalSince(last) >= interval else { return false }
            last = now
            return true
        }
    }
}
