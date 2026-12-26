import Foundation
import MirrorLink

/// Where files go and how fast: over the link, or over adb while the link does not reach the phone. Read
/// when a file starts, and the limit for each part of it.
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
    var onWaiting: @Sendable (Bool) -> Void = { _ in }
    /// These files of a folder stayed on the Mac.
    var onMissing: @Sendable (URL, [FileTransfer.Missing]) -> Void = { _, _ in }

    private let lock = NSLock()
    private var route = Route()
    private var stream: AdbByteStream?
    /// The transfer that runs, or ran last.
    private var linkInUse: (any FileLink)?

    func set(_ route: Route) { lock.withLock { self.route = route } }

    var present: Route { lock.withLock { route } }
    /// The link moves its transfers to a better path by itself.
    var movesByItself: Bool { lock.withLock { linkInUse != nil } }

    /// Sends one file or folder and returns its path on the phone. Runs off the main thread.
    func send(_ item: URL, progress: @escaping FileDropQueue.Progress) async throws -> String {
        let route = present
        lock.withLock { linkInUse = route.link }
        if let link = route.link {
            do {
                return try await send(item, over: link, progress)
            } catch LinkFailure.notSupported where !route.serial.isEmpty {
                // The helper is from an older Mirror until the next cable. adb is there now.
                lock.withLock { linkInUse = nil }
            }
        }
        if FileManifest.isFolder(item) { throw FolderNeedsLink() }
        return try pusher().push(item, progress: progress)
    }

    private func send(_ item: URL, over link: any FileLink, _ progress: @escaping FileDropQueue.Progress) async throws -> String {
        defer { onWaiting(false) }
        let outcome = try await FileTransfer(over: link).send(item, rate: { [weak self] in self?.present.limit }) { [onWaiting] state in
            onWaiting(state.isWaiting)
            _ = progress(Int64(clamping: state.sent), Int64(clamping: state.total))
        }
        if !outcome.missing.isEmpty { onMissing(item, outcome.missing) }
        return "\(AdbSyncPush.downloadDir)/\(outcome.savedName)"
    }

    /// Deletes what the phone holds of `item`, which the user stopped.
    func discard(_ item: URL) async {
        if let link = lock.withLock({ linkInUse }) { return await FileTransfer(over: link).drop(item) }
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
