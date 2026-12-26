import Foundation

/// Sends a `FileUpload` over one connection. After an error the board knows how far it got.
struct FileSender: Sendable {
    let connection: LinkConnection
    let board: FileUploadBoard
    /// For an app that asked for the file, not for Download.
    let isShared: Bool
    /// Bytes per second to stay under, or nil. Read before each part of a block.
    let rate: @Sendable () -> Int?
    let progress: @Sendable (FileUpload) -> Void
    /// Below the picture and the touches.
    private let queue = DispatchQueue(label: "dev.mirror.link.files", qos: .utility)
    private let disk = DispatchQueue(label: "dev.mirror.files", qos: .utility)

    init(
        _ connection: LinkConnection, _ board: FileUploadBoard, isShared: Bool, rate: @escaping @Sendable () -> Int?,
        progress: @escaping @Sendable (FileUpload) -> Void
    ) {
        self.connection = connection
        self.board = board
        self.isShared = isShared
        self.rate = rate
        self.progress = progress
    }

    /// The transfer was finished before this run began, so its item is an older copy.
    struct AlreadySaved: Error {}

    /// Returns the item's name on the phone.
    func run(_ id: UUID) async throws -> String {
        board.edit { $0.reopen() }
        board.noteSign()
        defer { connection.close() }
        do { return try await race(id) } catch {
            // The phone closes after `DropTransfer`, and the reading side may notice that first.
            guard let name = board.upload.savedName else { throw error }
            return name
        }
    }

    private func race(_ id: UUID) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { try await read() }
            group.addTask { throw LinkFailure.silent(waitingFor: "the answer to a file", after: try await board.silence()) }
            group.addTask { try await send(id) }
            defer { group.cancelAll() }
            guard let name = try await group.next() else { throw CancellationError() }
            return name
        }
    }

    private func read() async throws -> String {
        while let message = try await connection.next() {
            board.noteSign()
            try board.edit { try $0.received(message) }
            progress(board.upload)
        }
        throw LinkFailure.closed(waitingFor: "the answer to a file")
    }

    private func send(_ id: UUID) async throws -> String {
        if isShared { try await send(OpenShared(file: id)) } else { try await send(OpenTransfer(transfer: id)) }
        let opened = try await board.opened()
        if !opened.savedName.isEmpty, board.upload.savedName == nil {
            try await send(DropTransfer())
            throw AlreadySaved()
        }
        while true {
            switch try await board.step() {
            case .send(let message): try await send(message)
            case .file(let request, let index, let held): try await sendFile(request, index, held)
            case .finished(let name):
                try await send(DropTransfer())
                return name
            }
        }
    }

    private func sendFile(_ request: UInt32, _ index: Int, _ held: Data) async throws {
        let file = board.upload.manifest.files[index]
        let blocks: FileBlocks
        let first: Int
        do {
            (blocks, first) = try await onQueue {
                let blocks = try FileBlocks(file)
                return (blocks, try blocks.matching(held))
            }
            board.edit { $0.matched(request, blocks: first) }
            var ready = try await read(first, of: blocks)
            for number in first..<max(first, blocks.count) {
                guard board.upload.isOpen(request) else { return }
                guard let block = ready else { break }
                // Beside the sending, or the network would wait for the disk after each block.
                async let next = read(number + 1, of: blocks)
                try await send(FileBlock(request: request, index: UInt32(number), hash: block.hash, data: block.data))
                ready = try await next
            }
        } catch let error as CocoaError {
            return board.edit { $0.giveUp(request, "This Mac could not read it: \(error.localizedDescription)") }
        }
        // Half of the old version and half of the new one would be neither.
        guard let now = FileManifest.About(file.source), now.kind == .file else {
            return board.edit { $0.giveUp(request, "It is gone from this Mac.") }
        }
        guard now.size == file.size, now.modifiedMs == file.modifiedMs else { return board.edit { $0.changed(request, now) } }
        try await send(FinishFile(request: request))
    }

    private func send(_ message: some LinkPayload) async throws {
        try await connection.sendAll(message, on: queue, rate: rate) { board.noteSign() }
    }

    private func read(_ number: Int, of blocks: FileBlocks) async throws -> (data: Data, hash: Data)? {
        guard number < blocks.count else { return nil }
        return try await onQueue { try blocks.read(number) }
    }

    /// For the Mac's own files.
    private func onQueue<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { done in
            disk.async { done.resume(with: Result { try autoreleasepool(invoking: work) }) }
        }
    }
}
