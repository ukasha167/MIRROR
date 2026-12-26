import CryptoKit
import Foundation
@testable import MirrorLink

/// The phone's side of the files channel in memory, after the rules in protocol/README.md.
struct LinkFakeFiles: Sendable {
    struct Transfer: Sendable {
        var whole: [String: Data] = [:]
        var parts: [String: [Data]] = [:]
        var folders: Set<String> = []
        var savedName = ""
        /// Offers of the newest connection.
        var offers: [UInt32: OfferFile] = [:]
    }

    private(set) var transfers: [UUID: Transfer] = [:]
    /// Finished items: path to bytes.
    private(set) var download: [String: Data] = [:]
    private(set) var folders: Set<String> = []
    private(set) var blocks = 0
    /// What the phone offers.
    var offered: [UUID: Data] = [:]
    /// The connection breaks after this many bytes of a fetched file, once.
    var cutsFetchAt: Int?
    private var hasCutFetch = false
    /// A wrong hash at the end of a fetched file.
    var damages = false

    /// In parts of 1000 bytes.
    mutating func fetch(_ message: FetchFile) -> [any LinkPayload] {
        guard let data = offered[message.file] else { return [FetchEnded(outcome: .failed, hash: Data(), detail: "unknown")] }
        var answers: [any LinkPayload] = [FetchStarted(offset: message.offset)]
        let end = message.offset == 0 ? cutsFetchAt ?? data.count : data.count
        for start in stride(from: Int(message.offset), to: end, by: 1000) {
            answers.append(FetchData(data: data.subdata(in: start..<min(start + 1000, end))))
        }
        if end < data.count {
            (hasCutFetch, cutsFetchAt) = (true, nil)
            return answers
        }
        return answers + [FetchEnded(outcome: .done, hash: damages ? Data(count: 32) : Data(SHA256.hash(data: data)), detail: "")]
    }

    mutating func cutsFetch() -> Bool {
        defer { hasCutFetch = false }
        return hasCutFetch
    }
    private(set) var mostOpen = 0

    // What a test can set

    /// The connection breaks after each of these numbers of blocks.
    var cuts: Set<Int> = []
    private var lastCut = 0
    /// Answers in place of saving a block of this path, one after the other.
    var refusals: [String: [FileOutcome]] = [:]
    /// Keeps the answer to `FinishTransfer` for itself, once.
    var losesFinish = false
    private var hasLostFinish = false

    mutating func hold(_ id: UUID, _ path: String, _ data: Data) { transfers[id, default: Transfer()].whole[path] = data }
    mutating func holdPart(_ id: UUID, _ path: String, _ blocks: [Data]) { transfers[id, default: Transfer()].parts[path] = blocks }
    mutating func holdSaved(_ id: UUID, _ name: String) { transfers[id, default: Transfer()].savedName = name }

    mutating func cutsNow() -> Bool {
        if hasLostFinish { hasLostFinish = false; return true }
        guard blocks != lastCut, cuts.contains(blocks) else { return false }
        lastCut = blocks
        return true
    }

    mutating func answer(_ message: LinkMessage, _ id: UUID) -> [any LinkPayload] {
        let isNew = transfers[id] == nil
        var transfer = transfers[id] ?? Transfer()
        defer { transfers[id] = message.payload.messageType == .dropTransfer ? nil : transfer }
        switch message {
        case .openTransfer, .openShared:
            transfer.offers = [:]
            return [TransferOpened(resumed: !isNew, savedName: transfer.savedName)]
        case .offerFile(let offer):
            if transfer.whole[offer.path]?.count == Int(offer.size) { return [FileHeld(request: offer.request, complete: true, hashes: Data())] }
            transfer.offers[offer.request] = offer
            mostOpen = max(mostOpen, transfer.offers.count)
            let hashes = (transfer.parts[offer.path] ?? []).reduce(Data()) { $0 + Data(SHA256.hash(data: $1)) }
            return [FileHeld(request: offer.request, complete: false, hashes: hashes)]
        case .fileBlock(let block):
            guard let offer = transfer.offers[block.request] else { return [] }
            if var next = refusals[offer.path], !next.isEmpty {
                let outcome = next.removeFirst()
                refusals[offer.path] = next
                transfer.offers[block.request] = nil
                return [FileResult(request: block.request, outcome: outcome, detail: "test")]
            }
            var parts = Array((transfer.parts[offer.path] ?? []).prefix(Int(block.index)))
            guard parts.count == Int(block.index), Data(SHA256.hash(data: block.data)) == block.hash else {
                transfer.offers[block.request] = nil
                return [FileResult(request: block.request, outcome: .badBlock, detail: "a hole or a wrong hash")]
            }
            parts.append(block.data)
            transfer.parts[offer.path] = parts
            blocks += 1
            return [BlockSaved(request: block.request, index: block.index)]
        case .finishFile(let finish):
            guard let offer = transfer.offers.removeValue(forKey: finish.request) else { return [] }
            let data = (transfer.parts.removeValue(forKey: offer.path) ?? []).reduce(Data(), +)
            guard data.count == Int(offer.size) else { return [FileResult(request: finish.request, outcome: .badBlock, detail: "size")] }
            transfer.whole[offer.path] = data
            return [FileResult(request: finish.request, outcome: .done, detail: "")]
        case .makeFolder(let make):
            transfer.folders.insert(make.path)
            return [FileResult(request: make.request, outcome: .done, detail: "")]
        case .finishTransfer(let finish):
            guard transfer.whole.count == Int(finish.files) else {
                return [TransferFinished(outcome: .failed, savedName: "", detail: "\(transfer.whole.count) files")]
            }
            download.merge(transfer.whole) { $1 }
            folders.formUnion(transfer.folders)
            transfer.savedName = (transfer.whole.keys.first ?? transfer.folders.first ?? "").components(separatedBy: "/")[0]
            transfer.whole = [:]
            if losesFinish {
                losesFinish = false
                hasLostFinish = true
                return []
            }
            return [TransferFinished(outcome: .done, savedName: transfer.savedName, detail: "")]
        case .dropTransfer:
            return []
        default: return []
        }
    }
}
