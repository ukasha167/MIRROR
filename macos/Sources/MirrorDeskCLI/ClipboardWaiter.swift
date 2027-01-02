import Foundation
import MirrorDesk

/// Waits for `want` to arrive as a CLIPBOARD message on `session`.
final class ClipboardWaiter: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    private let want: String
    init(session: ScrcpyControlSession, want: String) {
        self.want = want
        session.onMessage = { [self] message in
            if case .clipboard(let text) = message, text == self.want { semaphore.signal() }
        }
    }
    func wait(seconds: Double) -> Bool { semaphore.wait(timeout: .now() + seconds) == .success }
}

final class LogBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var value = ""
    func append(_ s: String) { lock.withLock { value += s } }
    var text: String { lock.withLock { value } }
}
