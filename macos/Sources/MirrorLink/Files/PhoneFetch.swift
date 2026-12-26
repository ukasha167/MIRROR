import CoreServices
import CryptoKit
import Foundation

/// Why a file of the phone did not get to this Mac, apart from what `LinkFailure` tells.
public enum PhoneFetchFailure: Error, Equatable, Sendable, LocalizedError {
    /// The words are the phone's.
    case refused(String)
    /// What arrived is not what the phone has.
    case damaged
    case cannotWrite(String)

    public var errorDescription: String? {
        switch self {
        case .refused(let reason): "The phone could not send it. \(reason)"
        case .damaged: "It did not arrive whole. Try again."
        case .cannotWrite(let reason): "This Mac could not save it. \(reason)"
        }
    }
}

/// Takes one file from the phone. A lost connection does not end it: it goes on where it stopped, on any path, until the
/// phone was away for `FileTransfer.patience`. The file has its name only once it is whole.
public struct PhoneFetch: Sendable {
    private let link: any FileLink
    private let clock: any LinkClock
    /// The phone sends all the time, except while an app makes the file.
    static let silence = Duration.seconds(60)

    public init(over link: any FileLink, clock: any LinkClock = SystemLinkClock()) {
        self.link = link
        self.clock = clock
    }

    /// Writes to `place`, which must not exist. Until it is whole the file has another ending, and `onStart` gets that
    /// address. Nothing stays there after an error or when the task is cancelled.
    public func fetch(
        _ file: PhoneFile, to place: URL, onStart: @Sendable (URL) -> Void = { _ in }, progress: @escaping @Sendable (FileTransfer.Progress) -> Void = { _ in }
    ) async throws {
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Taking files from the phone")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let part = place.appendingPathExtension("\(UUID().uuidString.prefix(4)).mirrorpart")
        let sink = try Sink(part)
        defer { try? FileManager.default.removeItem(at: part) }
        onStart(part)

        var lastGain = clock.now
        var pause = Duration.zero
        while true {
            let before = sink.count
            do {
                try await receive(file, sink, progress)
                try sink.close()
                Self.quarantine(part)
                do { try FileManager.default.moveItem(at: part, to: place) } catch {
                    throw PhoneFetchFailure.cannotWrite(error.localizedDescription)
                }
                return
            } catch let failure as LinkFailure where failure.isPassing {
                try Task.checkCancellation()
                if sink.count > before { (lastGain, pause) = (clock.now, .zero) }
                guard clock.now - lastGain < FileTransfer.patience else { throw failure }
            }
            progress(.init(sent: sink.count, total: max(sink.count, file.size ?? 0), isWaiting: true))
            try await clock.sleep(for: pause)
            pause = min(max(pause * 2, .seconds(1)), FileTransfer.longestPause)
        }
    }

    /// macOS checks a program from the phone as it does one from the web.
    private static func quarantine(_ file: URL) {
        var file = file
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineAgentNameKey as String: "Mirror", kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
        ]
        try? file.setResourceValues(values)
    }

    private func receive(_ file: PhoneFile, _ sink: Sink, _ progress: @Sendable (FileTransfer.Progress) -> Void) async throws {
        let connection = try await link.openFiles()
        defer { connection.close() }
        try connection.send(FetchFile(file: file.id, offset: sink.count))
        while let message = try await next(connection) {
            switch message {
            case .fetchStarted(let start):
                guard start.offset == sink.count else { throw PhoneFetchFailure.damaged }
            case .fetchData(let data):
                try sink.write(data.data)
                progress(.init(sent: sink.count, total: max(sink.count, file.size ?? 0), isWaiting: false))
            case .fetchEnded(let end) where end.outcome == .done:
                guard end.hash == sink.hash, file.size == nil || file.size == sink.count else { throw PhoneFetchFailure.damaged }
                return
            case .fetchEnded(let end):
                throw PhoneFetchFailure.refused(end.detail)
            default:
                throw LinkFailure.unexpected(message.payload.messageType, expected: "a part of a file")
            }
        }
        throw LinkFailure.closed(waitingFor: "a file")
    }

    private func next(_ connection: LinkConnection) async throws(LinkFailure) -> LinkMessage? {
        do {
            return try await withDeadline(Self.silence, clock, else: LinkFailure.silent(waitingFor: "a file", after: Self.silence)) {
                try await connection.next()
            }
        } catch { throw LinkFailure(error) }
    }
}

/// The unfinished file and the hash of what is in it. One task at a time uses it.
private final class Sink: @unchecked Sendable {
    private let handle: FileHandle
    private var digest = SHA256()
    private(set) var count: UInt64 = 0

    init(_ file: URL) throws {
        guard FileManager.default.createFile(atPath: file.path, contents: nil) else {
            throw PhoneFetchFailure.cannotWrite("The folder takes no files.")
        }
        do { handle = try FileHandle(forWritingTo: file) } catch { throw PhoneFetchFailure.cannotWrite(error.localizedDescription) }
    }

    var hash: Data { Data(digest.finalize()) }

    func write(_ data: Data) throws {
        do { try handle.write(contentsOf: data) } catch { throw PhoneFetchFailure.cannotWrite(error.localizedDescription) }
        digest.update(data: data)
        count += UInt64(data.count)
    }

    func close() throws { try handle.close() }
}
