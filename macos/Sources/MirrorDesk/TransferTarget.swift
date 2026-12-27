import Foundation
import MirrorLink

/// Where files go and how fast: over the link, or over adb while the link does not reach the phone. Read
/// when a file starts, and the limit for each part of it. Several files can be on their way at once.
final class TransferTarget: @unchecked Sendable {
    struct Route {
        /// Empty: adb does not see the phone.
        var serial = ""
        var limit: Int?
        /// Nil: use adb.
        var link: (any FileLink)?
    }

    /// Only the link takes folders.
    struct FolderNeedsLink: LocalizedError {
        var errorDescription: String? { "Mirror can send a folder only to a paired phone. Pair it, or drop a zip file." }
    }

    /// The phone is out of reach, and the transfer goes on when it is back. Called on any thread.
    var onWaiting: @Sendable (URL, Bool) -> Void = { _, _ in }
    /// These files of a folder stayed on the Mac.
    var onMissing: @Sendable (URL, [FileTransfer.Missing]) -> Void = { _, _ in }

    private let lock = NSLock()
    private var route = Route()
    private var stream: AdbByteStream?
    /// Files that went over the link, until they are there or discarded.
    private var links: [URL: any FileLink] = [:]
    private var running = (link: 0, adb: 0)

    /// Files at the same time. adb has one socket here, which `abort` closes.
    static let mostOverLink = 3
    var most: Int { present.link == nil ? 1 : Self.mostOverLink }

    func set(_ route: Route) { lock.withLock { self.route = route } }

    var present: Route { lock.withLock { route } }
    /// The link moves its transfers to a better path by itself.
    var movesByItself: Bool { lock.withLock { running.adb == 0 } }

    /// Sends one file or folder and returns its path on the phone. Runs off the main thread.
    func send(_ item: URL, progress: @escaping FileDropQueue.Progress) async throws -> String {
        let route = present
        if let link = route.link {
            do {
                lock.withLock { links[item] = link }
                let path = try await send(item, over: link, progress)
                lock.withLock { links[item] = nil }
                return path
            } catch LinkFailure.notSupported where !route.serial.isEmpty {
                // The helper is from an older Mirror until the next cable. adb is there now.
                lock.withLock { links[item] = nil }
            }
        }
        if FileManifest.isFolder(item) { throw FolderNeedsLink() }
        lock.withLock { running.adb += 1 }
        defer { lock.withLock { running.adb -= 1 } }
        return try pusher().push(item, progress: progress)
    }

    private func send(_ item: URL, over link: any FileLink, _ progress: @escaping FileDropQueue.Progress) async throws -> String {
        lock.withLock { running.link += 1 }
        defer {
            lock.withLock { running.link -= 1 }
            onWaiting(item, false)
        }
        let outcome = try await FileTransfer(over: link).send(item, rate: { [weak self] in self?.share }) { [onWaiting] state in
            onWaiting(item, state.isWaiting)
            _ = progress(Int64(clamping: state.sent), Int64(clamping: state.total))
        }
        if !outcome.missing.isEmpty { onMissing(item, outcome.missing) }
        return "\(AdbSyncPush.downloadDir)/\(outcome.savedName)"
    }

    /// The part of the limit for one of the files that move now.
    private var share: Int? { lock.withLock { route.limit.map { $0 / max(1, running.link) } } }

    /// Deletes what the phone holds of `item`, which the user stopped.
    func discard(_ item: URL) async {
        if let link = lock.withLock({ links.removeValue(forKey: item) }) { return await FileTransfer(over: link).drop(item) }
        pusher().discard(item)
    }

    /// A push to the current serial. After a transport switch the queue restarts the file with
    /// a new pusher, which resumes from the last segment on the phone.
    private func pusher() -> AdbResumablePush {
        AdbResumablePush(sync: AdbSyncPush(
            serial: present.serial, rateLimit: { [weak self] in self?.present.limit },
            onStream: { [weak self] stream in self?.lock.withLock { self?.stream = stream } }))
    }

    /// Unblocks the socket the push thread is using.
    func abort() {
        lock.withLock { stream }?.abort()
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
