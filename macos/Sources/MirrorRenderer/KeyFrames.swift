import Foundation

/// Decides which decoded frames may be shown.
///
/// Every frame builds on the one before it, back to a key frame. So once a frame is lost, the
/// ones after it are wrong until the next key frame, even when the decoder reports success.
/// A run is a key frame and the frames that build on it.
struct KeyFrameGate {
    private var run = 0
    private var brokenRun = 0
    /// True until a key frame starts a run that still holds.
    private(set) var needsKeyFrame = true

    /// Returns the run a new frame belongs to, or nil when it must not be decoded.
    mutating func admit(isKey: Bool) -> Int? {
        if isKey {
            run += 1
            needsKeyFrame = false
        }
        return needsKeyFrame ? nil : run
    }

    /// The encoder starts again: nothing builds on the last run any more.
    mutating func restart() { needsKeyFrame = true }

    /// A frame of `run`, or by default of the current run, was lost. Returns true when that is
    /// the current run, which then ends.
    mutating func lose(run lost: Int? = nil) -> Bool {
        let lost = lost ?? run
        brokenRun = max(brokenRun, lost)
        guard lost == run else { return false }
        needsKeyFrame = true
        return true
    }

    func mayShow(run: Int) -> Bool { run > brokenRun }
}

/// Asks the phone for a key frame, at most once per `interval`: each request restarts the
/// phone's encoder.
final class KeyFrameRequester: @unchecked Sendable {
    private let interval: DispatchTimeInterval
    private let queue: DispatchQueue
    private let send: @Sendable () -> Void
    private let lock = NSLock()
    /// Set while requests are held back.
    private var waiting = false
    private var askAgain = false

    init(interval: DispatchTimeInterval = .seconds(1), queue: DispatchQueue, send: @escaping @Sendable () -> Void) {
        self.interval = interval
        self.queue = queue
        self.send = send
    }

    /// Sends now, or when the interval since the last request is over. The later request goes
    /// out only if `keyFrameArrived` has not been called by then. It cannot wait for the next
    /// frame to trigger it, because a phone with a still screen sends none. Returns true when it
    /// sent the request at once.
    @discardableResult func request() -> Bool {
        let now = lock.withLock {
            askAgain = waiting
            defer { waiting = true }
            return !waiting
        }
        guard now else { return false }
        send()
        queue.asyncAfter(deadline: .now() + interval) { [weak self] in self?.intervalOver() }
        return true
    }

    func keyFrameArrived() { lock.withLock { askAgain = false } }

    private func intervalOver() {
        let again = lock.withLock {
            waiting = false
            return askAgain
        }
        if again { request() }
    }
}
