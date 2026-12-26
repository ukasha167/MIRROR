import Foundation
import MirrorLink

/// Sends dropped files to the phone one at a time and reports progress for the menu bar.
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
    /// The file that already used its retry. Cleared when an attempt moves the file forward,
    /// since a resumed push that keeps progressing is worth another try.
    private var retried: UUID?
    /// Bytes done when this attempt's first progress report came in.
    private var attemptStart: Int64?

    private let push: @Sendable (URL, @escaping Progress) async throws -> String
    private var pending: [Item] = []
    private var running = false
    private var cancel = CancelFlag()
    /// The push of `current`.
    private var task: Task<Void, Never>?
    public private(set) var current: Item?
    /// Set when the file in flight should start again on a new transport (USB plugged in).
    private var restart = false
    /// Id of the file in flight. Progress tasks for an older file are dropped, since one can
    /// reach the main actor after that file's `finished` event.
    private var currentID = 0

    /// `push` runs off the main thread; tests pass a fake.
    public init(push: @escaping @Sendable (URL, @escaping Progress) async throws -> String) {
        self.push = push
    }

    public func enqueue(_ urls: [URL]) {
        let items = urls.map(Item.init)
        pending += items
        onAdd?(items)
        if !running { next() }
    }

    /// Stops the current file (adbd drops the partial copy) and clears the queue.
    public func cancelAll() {
        let waiting = pending
        pending.removeAll()
        waiting.forEach { onEnd?($0, false) }
        restart = false
        cancel.set()
        task?.cancel()
        onAbort?()
        guard let current else { return }
        // Report the stop now. The push thread may take seconds to notice on a slow link,
        // and the menu kept showing "Sending" until it did (hand test).
        currentID += 1
        onEvent?(.stopped(fileName: current.url.lastPathComponent))
        onEnd?(current, false)
    }

    /// Whether a file is in flight.
    public var isSending: Bool { current != nil }

    /// Stops the file in flight and sends it again from the start. The push reads its target
    /// when it starts, so the new copy goes over whatever transport is current then. adbd
    /// drops the partial copy of the first attempt.
    public func restartCurrent() {
        guard current != nil else { return }
        restart = true
        cancel.set()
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

    private func next() {
        guard !pending.isEmpty else {
            running = false
            onEvent?(.idle)
            return
        }
        running = true
        let item = pending.removeFirst()
        current = item
        let url = item.url
        let name = url.lastPathComponent
        let queued = pending.count
        let push = self.push
        cancel = CancelFlag()
        let cancel = self.cancel
        currentID += 1
        let id = currentID
        attemptStart = nil
        // Progress fires per 64 KiB chunk; forward about 20 updates a second at most.
        let throttle = ProgressThrottle(interval: 0.05)

        task = Task.detached { [weak self] in
            let result = await Self.result {
                try await push(url) { sent, total in
                    if throttle.shouldFire(done: sent >= total) {
                        Task { @MainActor in
                            guard let self, self.currentID == id else { return }
                            if let start = self.attemptStart {
                                if sent > start, self.retried == item.id { self.retried = nil }
                            } else {
                                self.attemptStart = sent
                            }
                            self.onEvent?(.progress(Status(fileName: name, sent: sent, total: total, queued: queued)))
                        }
                    }
                    return !cancel.isSet
                }
            }
            await MainActor.run {
                guard let self else { return }
                self.currentID += 1
                self.current = nil
                switch result {
                case .success(let remote):
                    self.onEvent?(.finished(fileName: name, remotePath: remote))
                    self.onEnd?(item, true)
                case .failure(is CancellationError) where self.restart:
                    self.restart = false
                    self.pending.insert(item, at: 0)
                case .failure where self.restart:
                    // The old transport died mid-write (cable pulled): send again on the new one.
                    self.restart = false
                    self.pending.insert(item, at: 0)
                case .failure where cancel.isSet:
                    // Stopped by the user (already reported), possibly mid-write.
                    self.onDiscard?(url)
                case .failure(let error) where self.retried != item.id && Self.mayRetry(error):
                    // Most failures mid-file are a lost transport (cable pulled, Wi-Fi dropped).
                    // Try once more after the controller has had time to find the phone again.
                    self.retried = item.id
                    self.onRetry?()
                    self.pending.insert(item, at: 0)
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: UInt64(self.retryDelay * 1_000_000_000))
                        self.next()
                    }
                    return
                case .failure(let error):
                    self.onEvent?(.failed(fileName: name, message: Self.describe(error)))
                    self.onEnd?(item, false)
                }
                if case .success = result { self.retried = nil }
                self.next()
            }
        }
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
