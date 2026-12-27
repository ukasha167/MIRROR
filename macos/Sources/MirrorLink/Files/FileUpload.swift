import Foundation

/// Decides what goes to the phone next. It knows neither files nor connections: `FileSender` carries the steps
/// out and hands in the answers.
///
/// It lives as long as the transfer. After a lost connection `reopen` keeps what the phone has confirmed.
struct FileUpload: Sendable {
    /// A 4 MiB block, as protocol/README.md says.
    static let block: UInt64 = 4 << 20
    /// Offers without an answer. Enough to keep the phone busy with small files.
    static let mostUnanswered = 64
    /// The phone closes the connection at 1024 open files.
    static let mostOpen = 512
    /// Tries of one file, when it changes on the way or the phone cannot write it.
    static let mostTries = 3

    enum Step: Sendable {
        case send(any LinkPayload)
        /// Send the blocks that the phone lacks, and `FinishFile`. `held` has the hash of each block it has.
        case file(request: UInt32, index: Int, held: Data)
        case finished(savedName: String)
    }

    private enum Item { case file(Int), folder(Int) }

    private(set) var manifest: FileManifest
    private(set) var missing: [FileTransfer.Missing]
    /// Set by `TransferOpened`.
    private(set) var opened: TransferOpened?
    /// The phone was asked to put the item in place, on this connection or an older one.
    private(set) var hasAskedToFinish = false

    private var waitingFiles: [Int]
    private var waitingFolders: [Int]
    private var open: [UInt32: Item] = [:]
    private var unanswered: Set<UInt32> = []
    private var held: [(request: UInt32, index: Int, hashes: Data)] = []
    private var tries: [Int: Int] = [:]
    /// Bytes the phone has of each file.
    private var bytes: [Int: UInt64] = [:]
    private(set) var savedBytes: UInt64 = 0
    private var arrived = 0
    private var arrivedFolders = 0
    private var lastRequest: UInt32 = 0
    private var isFinishing = false
    /// The item's name on the phone, once it is in place.
    private(set) var savedName: String?

    init(_ manifest: FileManifest) {
        self.manifest = manifest
        missing = manifest.skipped
        // From the end, because that is where an array is cheap to shorten.
        waitingFiles = manifest.files.indices.reversed()
        waitingFolders = manifest.emptyFolders.indices.reversed()
    }

    /// A new connection: everything that was open has to be offered again.
    mutating func reopen() {
        for item in open.values {
            switch item {
            case .file(let index):
                waitingFiles.append(index)
                setBytes(0, of: index)
            case .folder(let index): waitingFolders.append(index)
            }
        }
        waitingFiles.sort(by: >)
        open = [:]
        unanswered = []
        held = []
        opened = nil
        isFinishing = false
    }

    /// Nil: wait for an answer.
    mutating func next() throws(FileTransferFailure) -> Step? {
        if let savedName { return .finished(savedName: savedName) }
        guard opened != nil else { return nil }
        if unanswered.count < Self.mostUnanswered, open.count < Self.mostOpen {
            if let index = waitingFolders.popLast() {
                return .send(MakeFolder(request: request(.folder(index)), path: manifest.emptyFolders[index]))
            }
            if let index = waitingFiles.popLast() {
                let file = manifest.files[index]
                let request = request(.file(index))
                unanswered.insert(request)
                return .send(OfferFile(request: request, path: file.path, size: file.size, modifiedMs: file.modifiedMs))
            }
        }
        if !held.isEmpty {
            let next = held.removeFirst()
            return .file(request: next.request, index: next.index, held: next.hashes)
        }
        guard open.isEmpty, waitingFiles.isEmpty, waitingFolders.isEmpty, !isFinishing else { return nil }
        guard arrived + arrivedFolders > 0 else { throw .nothingArrived(missing.first?.reason ?? "") }
        isFinishing = true
        hasAskedToFinish = true
        return .send(FinishTransfer(files: UInt32(clamping: arrived)))
    }

    private mutating func request(_ item: Item) -> UInt32 {
        lastRequest &+= 1
        open[lastRequest] = item
        return lastRequest
    }

    // Answers

    mutating func received(_ message: LinkMessage) throws {
        switch message {
        case .transferOpened(let answer) where opened == nil:
            opened = answer
            // Only the answer to `FinishTransfer` got lost.
            if hasAskedToFinish, !answer.savedName.isEmpty { savedName = answer.savedName }
        case .fileHeld(let answer):
            unanswered.remove(answer.request)
            guard case .file(let index)? = open[answer.request] else { return }
            if answer.complete { settle(answer.request) } else { held.append((answer.request, index, answer.hashes)) }
        case .blockSaved(let answer):
            guard case .file(let index)? = open[answer.request] else { return }
            setBytes((UInt64(answer.index) + 1) * Self.block, of: index)
        case .fileResult(let answer):
            try received(answer)
        case .transferFinished(let answer) where isFinishing:
            guard answer.outcome == .done else { throw FileTransferFailure.notSaved(answer.detail) }
            savedName = answer.savedName
        default:
            throw LinkFailure.unexpected(message.payload.messageType, expected: "the answer to a file")
        }
    }

    private mutating func received(_ answer: FileResult) throws {
        unanswered.remove(answer.request)
        switch answer.outcome {
        case .done: settle(answer.request)
        case .noSpace: throw FileTransferFailure.noSpace(answer.detail)
        case .badName: giveUp(answer.request, words("The phone does not take a file with this name. Rename it and send it again."))
        case .badBlock, .failed: tryAgain(answer.request, words("The phone could not save it. Send it again."))
        }
    }

    private mutating func settle(_ request: UInt32) {
        switch open.removeValue(forKey: request) {
        case .file(let index)?:
            setBytes(manifest.files[index].size, of: index)
            arrived += 1
        case .folder?: arrivedFolders += 1
        case nil: break
        }
    }

    // What the sender finds in the Mac's files

    /// False once the phone refused the file: the rest of its blocks can stay here.
    func isOpen(_ request: UInt32) -> Bool { open[request] != nil }

    /// The phone has the first `count` blocks already.
    mutating func matched(_ request: UInt32, blocks count: Int) {
        guard case .file(let index)? = open[request] else { return }
        setBytes(UInt64(count) * Self.block, of: index)
    }

    mutating func changed(_ request: UInt32, _ about: FileManifest.About) {
        guard case .file(let index)? = open[request] else { return }
        setBytes(0, of: index)
        manifest.update(index, about)
        tryAgain(request, words("It changed while Mirror sent it. Send it again."))
    }

    mutating func giveUp(_ request: UInt32, _ reason: String) {
        switch open.removeValue(forKey: request) {
        case .file(let index)?:
            setBytes(0, of: index)
            missing.append(.init(path: manifest.files[index].path, reason: reason))
        case .folder(let index)?: missing.append(.init(path: manifest.emptyFolders[index], reason: reason))
        case nil: break
        }
    }

    private mutating func tryAgain(_ request: UInt32, _ reason: String) {
        guard case .file(let index)? = open[request], tries[index, default: 1] < Self.mostTries else {
            return giveUp(request, reason)
        }
        open[request] = nil
        held.removeAll { $0.request == request }
        tries[index, default: 1] += 1
        setBytes(0, of: index)
        waitingFiles.append(index)
    }

    private mutating func setBytes(_ count: UInt64, of index: Int) {
        let new = min(count, manifest.files[index].size)
        savedBytes = savedBytes - (bytes[index] ?? 0) + new
        bytes[index] = new
    }

    /// How long the phone may be silent. To answer an offer it reads what it has of the file, at 439 MB/s or more on
    /// a Pixel 7 Pro. To finish it counts all files.
    var patience: Duration {
        let reading = opened?.resumed != true ? 0 : unanswered.reduce(UInt64(0)) { sum, request in
            if case .file(let index)? = open[request] { sum + manifest.files[index].size } else { sum }
        }
        return .seconds(20) + .seconds(Double(reading) / 100_000_000) + (isFinishing ? .milliseconds(5 * arrived) : .zero)
    }
}
