import Foundation
import Testing
@testable import MirrorLink

/// A folder on this Mac that goes away with the test.
final class TestFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("mirror-files-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func write(_ path: String, _ data: Data) throws -> URL {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
        return file
    }
}

private func noise(_ count: Int) -> Data {
    var data = Data(count: count)
    data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, count) }
    return data
}

private let block = Int(FileUpload.block)

@Suite("Files to a fake phone over real TLS", .timeLimit(.minutes(1)))
struct FileTransferTests {
    private let phone: LinkFakePhone
    private let wifi = LinkTestFinder(.lastAddress)
    private let usb = LinkTestFinder(.usb)
    private let trigger = LinkTestTrigger()
    private let link: PhoneLink
    private let folder: TestFolder
    private let steps = LinkBox<[FileTransfer.Progress]>([])

    init() throws {
        let mac = try MacIdentity()
        phone = try LinkFakePhone(mac: mac, quiet: true)
        folder = try TestFolder()
        let store = MemoryPairingStore(identity: mac, phone: PairedPhone(
            serial: "SER1", model: "", certificate: phone.identity.certificate, port: 1))
        link = PhoneLink(store: store, finders: [wifi, usb], triggers: [trigger], build: "test")
    }

    private func start() async throws {
        wifi.paths.value = [try await phone.addPath()]
        try await link.start()
    }

    private func send(_ item: URL, rate: Int? = nil) async throws -> FileTransfer.Outcome {
        try await FileTransfer(over: link).send(item, rate: { rate }) { [steps] step in steps.edit { $0.append(step) } }
    }

    @Test("A folder with a large file, small ones, an empty one and an empty folder")
    func wholeFolder() async throws {
        try await start()
        let film = noise(2 * block + 77)
        var expected = ["Trip/film.mp4": film, "Trip/empty.txt": Data()]
        try folder.write("Trip/film.mp4", film)
        try folder.write("Trip/empty.txt", Data())
        for number in 0..<700 {
            let data = noise(100 + number)
            expected["Trip/day/\(number).jpg"] = data
            try folder.write("Trip/day/\(number).jpg", data)
        }
        try FileManager.default.createDirectory(at: folder.url.appendingPathComponent("Trip/nothing"), withIntermediateDirectories: true)
        let outcome = try await send(folder.url.appendingPathComponent("Trip"))
        #expect(outcome == .init(savedName: "Trip", missing: []))
        let files = await phone.files
        #expect(files.download == expected)
        #expect(files.folders == ["Trip/nothing"])
        #expect(files.mostOpen <= FileUpload.mostOpen)
        #expect(await linkEventually { await phone.files.transfers.isEmpty })
        let total = UInt64(expected.values.reduce(0) { $0 + $1.count })
        #expect(steps.value.last == .init(sent: total, total: total, isWaiting: false))
        #expect(steps.value.map(\.sent) == steps.value.map(\.sent).sorted())
    }

    @Test("A block of exactly 4 MiB, larger than what may wait to be sent")
    func oneBlock() async throws {
        try await start()
        let data = noise(block)
        _ = try await send(folder.write("a.bin", data))
        #expect(await phone.files.download == ["a.bin": data])
    }

    @Test("The connection breaks three times: no block goes twice")
    func cuts() async throws {
        try await start()
        await phone.changeFiles { $0.cuts = [1, 3, 4] }
        let film = noise(5 * block + 5)
        _ = try await send(folder.write("film.mp4", film))
        #expect(await phone.files.download == ["film.mp4": film])
        #expect(await phone.files.blocks == 6)
        #expect(await phone.count(.openTransfer) == 4)
        #expect(steps.value.contains(where: \.isWaiting) && steps.value.last?.isWaiting == false)
    }

    @Test("A phone that goes silent without closing is noticed, and the transfer waits for it")
    func silence() async throws {
        try await start()
        let path = try #require(wifi.paths.value.first)
        let film = noise(3 * block)
        let file = try folder.write("film.mp4", film)
        let clock = LinkTestClock()
        let sending = Task { [link, steps] in
            try await FileTransfer(over: link, clock: clock).send(file, rate: { 8_000_000 }) { step in steps.edit { $0.append(step) } }
        }
        #expect(await linkEventually { await phone.files.blocks == 1 })
        await phone.silence(path)
        #expect(await linkEventually {
            clock.advance(.seconds(1))
            return steps.value.last?.isWaiting == true
        })
        await phone.unsilence(path)
        #expect(await linkEventually {
            clock.advance(.milliseconds(20))
            return await !phone.files.download.isEmpty
        })
        _ = try await sending.value
        #expect(await phone.files.download == ["film.mp4": film])
    }

    @Test("A phone that stays away ends the transfer after ten minutes")
    func goneForGood() async throws {
        let clock = LinkTestClock()
        let file = try folder.write("a.txt", Data("a".utf8))
        try await link.start()
        let start = clock.now
        let sending = Task { [link] in try await FileTransfer(over: link, clock: clock).send(file) }
        let failure = LinkBox<LinkFailure?>(nil)
        let watch = Task { do { _ = try await sending.value } catch { failure.value = error as? LinkFailure } }
        #expect(await linkEventually {
            clock.advance(.seconds(5))
            return failure.value != nil
        })
        await watch.value
        #expect(failure.value == .notConnected)
        #expect(clock.now - start >= FileTransfer.patience)
    }

    @Test("A second try after Mirror was closed goes on, and sends again what differs")
    func resume() async throws {
        try await start()
        let film = noise(3 * block)
        let file = try folder.write("film.mp4", film)
        let first = film.prefix(block)
        await phone.changeFiles { $0.holdPart(FileTransfer.id(of: file), "film.mp4", [Data(first), Data(count: block)]) }
        _ = try await send(file)
        #expect(await phone.files.download == ["film.mp4": film])
        #expect(await phone.files.blocks == 2)
    }

    @Test("A cable that arrives takes the transfer over")
    func cable() async throws {
        try await start()
        let film = noise(4 * block)
        let file = try folder.write("film.mp4", film)
        let sending = Task { try await send(file, rate: 6_000_000) }
        #expect(await linkEventually { await phone.files.blocks > 0 })
        usb.paths.value = [try await phone.addPath(.usb)]
        trigger.fire()
        #expect(await linkEventually { await phone.count(.openTransfer) == 2 })
        _ = try await sending.value
        #expect(await phone.files.download == ["film.mp4": film])
        #expect(await phone.files.blocks == 4)
    }

    @Test("The last answer gets lost: the item is there once")
    func lostFinish() async throws {
        try await start()
        await phone.changeFiles { $0.losesFinish = true }
        #expect(try await send(folder.write("a.txt", Data("a".utf8))).savedName == "a.txt")
        #expect(await phone.count(.finishTransfer) == 1)
    }

    @Test("An item that was saved by an older run is sent again, as the user asked")
    func savedBefore() async throws {
        try await start()
        let file = try folder.write("a.txt", Data("new".utf8))
        await phone.changeFiles { $0.holdSaved(FileTransfer.id(of: file), "a.txt") }
        _ = try await send(file)
        #expect(await phone.files.download == ["a.txt": Data("new".utf8)])
    }

    @Test("A file that is gone from the folder since the last try does not come along")
    func staleFile() async throws {
        try await start()
        try folder.write("Trip/a.txt", Data("a".utf8))
        let item = folder.url.appendingPathComponent("Trip")
        await phone.changeFiles { $0.hold(FileTransfer.id(of: item), "Trip/old.txt", Data("old".utf8)) }
        _ = try await send(item)
        #expect(await phone.files.download == ["Trip/a.txt": Data("a".utf8)])
    }

    @Test("A wrong block goes again. A file that never works stays out, and the rest arrives")
    func refusals() async throws {
        try await start()
        try folder.write("Trip/a.txt", Data("a".utf8))
        try folder.write("Trip/b.txt", Data("b".utf8))
        try folder.write("Trip/c.txt", Data("c".utf8))
        await phone.changeFiles { $0.refusals = ["Trip/a.txt": [.badBlock], "Trip/b.txt": [.failed, .failed, .failed, .failed]] }
        let outcome = try await send(folder.url.appendingPathComponent("Trip"))
        #expect(outcome.missing == [.init(path: "Trip/b.txt", reason: "The phone could not save it. Send it again.")])
        #expect(await phone.files.download.keys.sorted() == ["Trip/a.txt", "Trip/c.txt"])
    }

    @Test("A full phone ends the transfer with words for the user")
    func noSpace() async throws {
        try await start()
        await phone.changeFiles { $0.refusals = ["a.txt": [.noSpace]] }
        let file = try folder.write("a.txt", Data("a".utf8))
        await #expect(throws: FileTransferFailure.noSpace("test")) { try await send(file) }
    }

    @Test("Stopping ends it at once, and drop deletes what arrived")
    func stop() async throws {
        try await start()
        let file = try folder.write("film.mp4", noise(4 * block))
        let sending = Task { try await send(file, rate: 6_000_000) }
        #expect(await linkEventually { await phone.files.blocks > 0 })
        sending.cancel()
        await #expect(throws: CancellationError.self) { try await sending.value }
        #expect(await !phone.files.transfers.isEmpty)
        await FileTransfer(over: link).drop(file)
        #expect(await linkEventually { await phone.files.transfers.isEmpty })
        #expect(await phone.files.download.isEmpty)
    }

    @Test("A helper without the files channel is not asked")
    func oldHelper() async throws {
        await phone.change { $0.minor = 13 }
        try await start()
        let file = try folder.write("a.txt", Data("a".utf8))
        await #expect(throws: LinkFailure.notSupported(.openTransfer, phone: "1.13")) { try await send(file) }
        #expect(await phone.count(.openTransfer) == 0)
    }
}

@Suite("What a dropped folder holds")
struct FileManifestTests {
    private let folder: TestFolder
    init() throws { folder = try TestFolder() }

    @Test("Clean names, no two the same, and no links or Finder notes")
    func names() throws {
        for name in ["what?.txt", "what_.txt", ".DS_Store", "in/v1.2/x", "say \"hi\""] { try folder.write("T/\(name)", Data()) }
        try FileManager.default.createSymbolicLink(at: folder.url.appendingPathComponent("T/loop"), withDestinationURL: folder.url)
        let manifest = try FileManifest(of: folder.url.appendingPathComponent("T"))
        #expect(manifest.files.map(\.path).sorted() == ["T/in/v1.2/x", "T/say 'hi'", "T/what_ (1).txt", "T/what_.txt"])
        #expect(manifest.skipped.map(\.path) == ["T/loop"])
        #expect(manifest.emptyFolders.isEmpty)
    }

    @Test("The two forms of one letter are the same name")
    func composed() { #expect(PhoneFileName.clean("e\u{301}.txt").unicodeScalars.count == 5) }

    @Test("A dropped link is followed, an empty folder counts, and nothing there is an error")
    func edges() throws {
        let file = try folder.write("real.txt", Data("abc".utf8))
        let alias = folder.url.appendingPathComponent("alias.txt")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
        #expect(try FileManifest(of: alias).files.map(\.path) == ["alias.txt"])
        #expect(try FileManifest(of: alias).bytes == 3)
        let empty = folder.url.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        #expect(try FileManifest(of: empty).emptyFolders == ["empty"])
        #expect(throws: FileTransferFailure.cannotRead("none")) { try FileManifest(of: folder.url.appendingPathComponent("none")) }
    }
}
