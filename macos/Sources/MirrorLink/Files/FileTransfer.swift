import CryptoKit
import Foundation

/// Opens connections for files. `PhoneLink` does, and it closes one when it finds a better path.
public protocol FileLink: Sendable {
    func openFiles() async throws(LinkFailure) -> LinkConnection
}

/// Sends one dropped file or folder to the phone's Download folder. A lost connection does not end it: it goes on
/// at the last good block, on any path, until the phone was away for `patience`.
///
/// With an `offer`, the file goes to the app that asked for it and not to Download.
public struct FileTransfer: Sendable {
    public struct Progress: Equatable, Sendable {
        /// Bytes that the phone has written down. They never go back.
        public var sent: UInt64
        public var total: UInt64
        /// The phone is out of reach.
        public var isWaiting: Bool
    }

    /// A file that stayed on the Mac.
    public struct Missing: Equatable, Sendable {
        /// From the dropped folder on.
        public let path: String
        public let reason: String
    }

    public struct Outcome: Equatable, Sendable {
        /// The item's name in Download. It differs from the Mac's when that one was taken.
        public let savedName: String
        public let missing: [Missing]
    }

    static let patience = Duration.seconds(600)
    static let longestPause = Duration.seconds(5)

    private let link: any FileLink
    private let clock: any LinkClock
    private let offer: UUID?

    public init(over link: any FileLink, for offer: UUID? = nil, clock: any LinkClock = SystemLinkClock()) {
        self.link = link
        self.offer = offer
        self.clock = clock
    }

    /// The same item has the same id after Mirror was closed, so what the phone holds of it is not sent twice.
    static func id(of item: URL) -> UUID {
        let hash = Array(SHA256.hash(data: Data("mirror transfer \(item.standardizedFileURL.path)".utf8)))
        return hash.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    /// Cancelling the task stops it at once and leaves what arrived on the phone. `drop` deletes that.
    public func send(
        _ item: URL, rate: @escaping @Sendable () -> Int? = { nil }, progress: @escaping @Sendable (Progress) -> Void = { _ in }
    ) async throws -> Outcome {
        // Neither a nap of this app nor the Mac's own sleep may stop it.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Sending files to the phone")
        defer { ProcessInfo.processInfo.endActivity(activity) }

        let id = offer ?? Self.id(of: item)
        let manifest = try FileManifest(of: item)
        let reporter = Reporter(total: manifest.bytes, clock.now, progress)
        var board = FileUploadBoard(FileUpload(manifest), clock: clock)
        var pause = Duration.zero
        var hasStartedOver = false
        while true {
            let began = reporter.lastGain
            do {
                let connection = try await link.openFiles()
                // The old one's wake-ups ended with its connection.
                board = FileUploadBoard(board.upload, clock: clock)
                let sender = FileSender(connection, board, isShared: offer != nil, rate: rate) { [clock] in reporter.report($0, clock.now) }
                return Outcome(savedName: try await sender.run(id), missing: board.upload.missing)
            } catch {
                try Task.checkCancellation()
                switch error {
                case is FileSender.AlreadySaved:
                    continue
                case FileTransferFailure.notSaved where board.upload.opened?.resumed == true && !hasStartedOver:
                    // The phone may hold files that are gone from the folder since an earlier try.
                    hasStartedOver = true
                    try await drop(id)
                    board = FileUploadBoard(FileUpload(try FileManifest(of: item)), clock: clock)
                    continue
                case let failure as LinkFailure where failure.isPassing:
                    guard clock.now - reporter.lastGain < Self.patience else { throw failure }
                default:
                    throw error
                }
            }
            if reporter.lastGain > began { pause = .zero }
            reporter.wait()
            try await clock.sleep(for: pause)
            pause = min(max(pause * 2, .seconds(1)), Self.longestPause)
        }
    }

    /// Deletes what the phone holds of an unfinished transfer. Without a connection the phone does it after a week.
    public func drop(_ item: URL) async { try? await drop(offer ?? Self.id(of: item)) }

    private func drop(_ id: UUID) async throws(LinkFailure) {
        let connection = try await link.openFiles()
        if offer == nil { try connection.send(OpenTransfer(transfer: id)) } else { try connection.send(OpenShared(file: id)) }
        connection.close(after: DropTransfer())
        // The phone closes when it is done.
        while try await connection.next() != nil {}
    }
}

/// Keeps the numbers from going back when a new connection starts to compare.
private final class Reporter: @unchecked Sendable {
    private let lock = NSLock()
    private var last: FileTransfer.Progress
    private var gainedAt: Duration
    private let progress: @Sendable (FileTransfer.Progress) -> Void

    init(total: UInt64, _ now: Duration, _ progress: @escaping @Sendable (FileTransfer.Progress) -> Void) {
        last = .init(sent: 0, total: total, isWaiting: false)
        gainedAt = now
        self.progress = progress
        progress(last)
    }

    /// When the phone last wrote something new.
    var lastGain: Duration { lock.withLock { gainedAt } }

    func report(_ upload: FileUpload, _ now: Duration) {
        lock.withLock {
            let sent = max(last.sent, upload.savedBytes)
            if sent > last.sent { gainedAt = now }
            tell(.init(sent: sent, total: max(sent, upload.manifest.bytes), isWaiting: false))
        }
    }

    func wait() {
        lock.withLock { tell(.init(sent: last.sent, total: last.total, isWaiting: true)) }
    }

    private func tell(_ new: FileTransfer.Progress) {
        guard new != last else { return }
        last = new
        progress(new)
    }
}

extension LinkFailure {
    /// The phone may come back by itself.
    var isPassing: Bool {
        switch self {
        case .refused, .unreachable, .silent, .closed, .tls, .notConnected, .cancelled, .helper: true
        case .wrongPhoneCertificate, .macCertificateRefused, .badMacIdentity, .localNetworkDenied, .versionMismatch, .notSupported,
             .phone, .unexpected, .malformed, .sendQueueFull, .notPaired: false
        }
    }
}
