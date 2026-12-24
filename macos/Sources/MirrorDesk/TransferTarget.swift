import Foundation

/// Where a push goes and how fast, read by the push thread when a file starts and per chunk.
final class TransferTarget: @unchecked Sendable {
    private let lock = NSLock()
    private var serial = ""
    private var limit: Int?
    private var stream: AdbByteStream?

    /// A push to the current serial. After a transport switch the queue restarts the file with
    /// a new pusher, which resumes from the last segment on the phone.
    func pusher() -> AdbResumablePush {
        let serial = snapshot.serial
        return AdbResumablePush(sync: AdbSyncPush(
            serial: serial, rateLimit: { [weak self] in self?.snapshot.limit },
            onStream: { [weak self] stream in self?.lock.withLock { self?.stream = stream } }))
    }

    /// Unblocks the socket the push thread is using.
    func abort() {
        lock.withLock { stream }?.abort()
    }

    func set(serial: String, limit: Int?) {
        lock.withLock {
            self.serial = serial
            self.limit = limit
        }
    }

    var snapshot: (serial: String, limit: Int?) { lock.withLock { (serial, limit) } }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
