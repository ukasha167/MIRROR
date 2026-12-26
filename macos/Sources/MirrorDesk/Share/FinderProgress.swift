import Foundation
import MirrorLink

/// The ring on a file's icon in Finder while the file comes from the phone. Any thread may call it.
final class FinderProgress: @unchecked Sendable {
    private let progress: Progress
    private let lock = NSLock()
    private var isShown = false

    init(size: UInt64?) {
        progress = Progress(totalUnitCount: size.map { Int64(clamping: $0) } ?? -1)
        progress.kind = .file
        progress.fileOperationKind = .downloading
        progress.isCancellable = false
        progress.isPausable = false
    }

    /// The unfinished file, which has to exist by now.
    func begin(_ file: URL) {
        lock.withLock {
            guard !isShown else { return }
            isShown = true
            progress.fileURL = file
            progress.publish()
        }
    }

    func show(_ state: FileTransfer.Progress) { progress.completedUnitCount = Int64(clamping: state.sent) }

    func end() {
        lock.withLock {
            guard isShown else { return }
            isShown = false
            progress.unpublish()
        }
    }
}
