import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink

@Suite("Files and copies between the Mac and apps, over real TLS", .timeLimit(.minutes(1)))
@MainActor
struct ShareTests {
    private let phone: LinkFakePhone
    private let wifi = LinkTestFinder(.lastAddress)
    private let link: PhoneLink
    private let folder: TestFolder
    private let transfers = TransferCenter()
    private let center: ShareCenter
    private let pasteboard = NSPasteboard(name: .init("mirror-test-\(UUID().uuidString)"))

    init() throws {
        let mac = try MacIdentity()
        phone = try LinkFakePhone(mac: mac, quiet: true)
        folder = try TestFolder()
        let store = MemoryPairingStore(identity: mac, phone: PairedPhone(
            serial: "SER1", model: "", certificate: phone.identity.certificate, port: 1))
        link = PhoneLink(store: store, finders: [wifi], triggers: [LinkTestTrigger()], build: "test")
        center = ShareCenter(transfers: transfers)
    }

    private func start() async throws {
        wifi.paths.value = [try await phone.addPath()]
        center.onReady = { [center] in center.send([WatchClipboard(on: true)]) }
        center.link = link
        try await link.start()
        #expect(await came(.watchClipboard, 1))
    }

    private func item(_ data: Data, size: UInt64? = nil, name: String = "a.jpg") async -> PhoneFile {
        let id = UUID()
        await phone.changeFiles { $0.offered[id] = data }
        return PhoneFile(id: id, name: name, mime: "image/jpeg", size: size ?? UInt64(data.count))
    }

    private func came(_ type: LinkMessageType, _ count: Int) async -> Bool {
        let phone = phone
        return await linkEventually { await phone.count(type) == count }
    }

    private var inFolder: [String] { get throws { try FileManager.default.contentsOfDirectory(atPath: folder.url.path).sorted() } }

    @Test("A file of the phone goes on after a break and arrives whole")
    func fetch() async throws {
        try await start()
        let data = Data((0..<10_500).map { UInt8(truncatingIfNeeded: $0 * 7) })
        await phone.changeFiles { $0.cutsFetchAt = 4_000 }
        let file = await item(data)
        let place = try await center.fetch(file, to: folder.url.appendingPathComponent("a.jpg"))
        #expect(try Data(contentsOf: place) == data)
        #expect(try inFolder == ["a.jpg"] && transfers.jobs.isEmpty)
        let offsets = await phone.received.compactMap { if case .fetchFile(let fetch) = $0 { fetch.offset } else { nil } }
        #expect(offsets == [0, 4_000])
    }

    @Test("A damaged file, one of another size and an unknown one leave nothing")
    func badFetches() async throws {
        try await start()
        let place = folder.url.appendingPathComponent("a.jpg")
        await phone.changeFiles { $0.damages = true }
        let damaged = await item(Data(count: 50))
        await #expect(throws: PhoneFetchFailure.damaged) { try await center.fetch(damaged, to: place) }
        await phone.changeFiles { $0.damages = false }
        let short = await item(Data(count: 50), size: 51)
        await #expect(throws: PhoneFetchFailure.damaged) { try await center.fetch(short, to: place) }
        let unknown = PhoneFile(id: UUID(), name: "x", mime: "", size: 1)
        await #expect(throws: PhoneFetchFailure.refused("unknown")) { try await center.fetch(unknown, to: place) }
        #expect(try inFolder.isEmpty)
    }

    @Test("An app that wants an offered file gets it, and not in Download. An unknown one is refused.")
    func want() async throws {
        try await start()
        let file = try folder.write("photo.png", Data([1, 2, 3]))
        let offer = try #require(ShareOffer(file: file))
        #expect(offer.mime == "image/png" && offer.size == 3)
        _ = center.offer([offer])
        await phone.share([WantFile(file: offer.id)])
        #expect(await came(.dropTransfer, 1))
        #expect(await phone.files.download["photo.png"] == Data([1, 2, 3]))
        #expect(await phone.count(.openTransfer) == 0)
        await phone.share([WantFile(file: UUID())])
        #expect(await came(.fileUnavailable, 1))
        #expect(ShareOffer(file: folder.url) == nil)
    }

    @Test("Text goes to the phone once with its style, and secrets stay")
    func copyOut() async throws {
        try await start()
        let clipboard = ShareClipboard(center, pasteboard: pasteboard)
        clipboard.start()
        pasteboard.clearContents()
        pasteboard.setString("hi", forType: .string)
        pasteboard.setString("<b>hi</b>", forType: .html)
        #expect(clipboard.sync() && !clipboard.sync())
        pasteboard.clearContents()
        pasteboard.setString("secret", forType: .string)
        pasteboard.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        #expect(!clipboard.sync() && !clipboard.sync(isPaste: true))
        pasteboard.clearContents()
        pasteboard.writeObjects([try folder.write("b.txt", Data([9])) as NSURL])
        #expect(clipboard.sync())
        #expect(await came(.setClipboard, 2))
        let sent = await phone.received.compactMap { if case .setClipboard(let clip) = $0 { clip } else { nil } }
        #expect(sent == [SetClipboard(text: Data("hi".utf8), html: Data("<b>hi</b>".utf8), files: 0), SetClipboard(text: Data(), html: Data(), files: 1)])
        clipboard.stop()
    }

    @Test("A copy older than the connection goes only with a paste")
    func oldCopy() async throws {
        try await start()
        pasteboard.clearContents()
        pasteboard.setString("old", forType: .string)
        let clipboard = ShareClipboard(center, pasteboard: pasteboard)
        clipboard.start()
        #expect(!clipboard.sync() && clipboard.sync(isPaste: true) && !clipboard.sync(isPaste: true))
        clipboard.stop()
    }

    @Test("A copy on the phone comes to the Mac and does not go back. A link is one.")
    func copyIn() async throws {
        try await start()
        let clipboard = ShareClipboard(center, pasteboard: pasteboard)
        clipboard.start()
        center.onClipboard = { clipboard.received($0) }
        await phone.share([PhoneClipboard(text: Data("https://example.com/a".utf8), html: Data(), files: 0)])
        for _ in 0..<300 where pasteboard.string(forType: .URL) == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(pasteboard.string(forType: .URL) == "https://example.com/a")
        #expect(!clipboard.sync() && !clipboard.sync(isPaste: true))
        clipboard.stop()
    }

    @Test("A copied file comes when something pastes it")
    func pasteFile() async throws {
        try await start()
        let clipboard = ShareClipboard(center, pasteboard: pasteboard)
        clipboard.start()
        let file = await item(Data([5, 6, 7]), name: "../x/pic.jpg")
        clipboard.received(.init(files: [file]))
        #expect(await phone.count(.fetchFile) == 0)
        let promise = PastePromise(file, center)
        let pasted = NSPasteboardItem()
        promise.pasteboard(nil, item: pasted, provideDataForType: .fileURL)
        let place = try #require(pasted.string(forType: .fileURL).flatMap(URL.init(string:)))
        #expect(place.lastPathComponent == "pic.jpg")
        #expect(try Data(contentsOf: place) == Data([5, 6, 7]))
        promise.pasteboard(nil, item: pasted, provideDataForType: .fileURL)
        #expect(await phone.count(.fetchFile) == 1)
        try FileManager.default.removeItem(at: place.deletingLastPathComponent())
        clipboard.stop()
    }

    @Test("Names from the phone stay in the folder", arguments: [
        ("../../a.txt", "a.txt"), (".hidden", "hidden.jpeg"), ("", "From the phone.jpeg"), ("a:b\u{7}.jpg", "a-b.jpg"), ("..", "From the phone.jpeg"), ("photo", "photo.jpeg"),
    ])
    func names(name: String, clean: String) {
        #expect(PhoneFile(id: UUID(), name: name, mime: "image/jpeg", size: .max).name == clean)
        #expect(PhoneFile(id: UUID(), name: name, mime: "image/jpeg", size: .max).size == nil)
    }

    @Test("The recent files come as one list")
    func recents() async throws {
        try await start()
        async let list = center.recents()
        #expect(await came(.listRecents, 1))
        let file = RecentFile(request: 1, file: UUID(), name: "a.jpg", mime: "image/jpeg", size: 1, modifiedMs: 2)
        await phone.share([file, RecentList(request: 1, outcome: .done, count: 1, detail: "")])
        #expect(await list == [file])
    }
}

@Suite("One list of what moves")
@MainActor
struct TransferCenterTests {
    @Test("Several jobs count as one")
    func whole() {
        let center = TransferCenter()
        #expect(center.whole == nil)
        var film = TransferCenter.Job(name: "film.mp4", toPhone: true, done: 50, total: 100)
        center.update(film)
        #expect(center.whole?.name == "film.mp4" && center.whole?.percent == 50)
        film.done = 999
        film.total = 1000
        center.update(film)
        #expect(center.jobs.count == 1 && center.whole?.percent == 99)
        center.update(.init(name: "b", toPhone: false, done: 0, total: 1000))
        #expect(center.whole?.files == 2 && center.whole?.name == "2 files" && center.whole?.percent == 49)
        center.jobs.forEach { center.end($0.id) }
        #expect(center.whole == nil)
    }

    @Test("A file that arrived still counts while others move. A failed one does not, nor one without a size.")
    func ended() {
        let center = TransferCenter()
        let jobs = (0..<4).map { TransferCenter.Job(name: "\($0)", toPhone: true, done: $0 == 0 ? 90 : 0, total: $0 == 3 ? 0 : 100) }
        center.update(jobs)
        #expect(center.whole?.percent == 30)
        center.end(jobs[0].id, isThere: true)
        #expect(center.whole?.percent == 33 && center.whole?.files == 4)
        center.end(jobs[1].id)
        #expect(center.whole?.percent == 50 && center.whole?.files == 3)
        center.end(jobs[2].id, isThere: true)
        center.end(jobs[3].id, isThere: true)
        #expect(center.whole == nil)
        center.update(jobs[1])
        #expect(center.whole?.percent == 0 && center.whole?.files == 1)
    }

    @Test("Each dropped file is a job, also the ones that wait, and stopping takes all away")
    func queue() async throws {
        let desk = DeskController(adb: nil, server: nil, locator: { PhoneLocator(adb: $0) })
        let gate = AsyncStream<Void>.makeStream()
        let queue = FileDropQueue { _, progress in
            _ = progress(50, 100)
            for await _ in gate.stream { break }
            return "/sdcard/Download/a"
        }
        var ended: [Bool] = []
        queue.onAdd = { desk.transfers.update($0.map { .init(id: $0.id, name: $0.url.lastPathComponent, toPhone: true, total: 100) }) }
        queue.onEnd = { desk.transfers.end($0.id, isThere: $1); ended.append($1) }
        queue.enqueue(["a", "b", "c"].map { URL(fileURLWithPath: "/tmp/\($0)") })
        #expect(desk.transfers.jobs.map(\.name) == ["a", "b", "c"] && queue.current?.id == desk.transfers.jobs[0].id)
        gate.continuation.yield()
        for _ in 0..<300 where ended.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(ended == [true] && desk.transfers.whole?.percent == 33)
        queue.cancelAll()
        #expect(ended == [true, false, false] && desk.transfers.whole == nil)
        gate.continuation.finish()
    }

    @Test("The toolbar's button is a ring while files move, and the shelf shows them grey in their place")
    func ringAndShelf() throws {
        let center = ShareCenter(transfers: TransferCenter())
        let button = try #require(ChromeButton.symbol(.shelf) as? TransferButton)
        button.follow(center.transfers)
        let plain = button.image
        #expect(plain != nil && button.fraction == nil)
        let shelf = RecentShelf(center)
        let files = ["a.jpg", "b.mp4"].map { RecentFile(request: 1, file: UUID(), name: $0, mime: "", size: 100, modifiedMs: 0) }
        shelf.show(files)
        let coming = TransferCenter.Job(name: "b.mp4", toPhone: false, done: 20, total: 100, file: files[1].file)
        let going = TransferCenter.Job(name: "c.pdf", toPhone: true, done: 80, total: 100)
        center.transfers.update(coming, going)
        #expect(button.image == nil && button.fraction == 0.5 && button.percent == 50 && button.toolTip == "2 files: 50%")
        #expect(shelf.entries.map(\.name) == ["c.pdf", "a.jpg", "b.mp4"])
        #expect(shelf.entries.map { $0.job?.fraction } == [0.8, nil, 0.2])
        let cell = RecentCell()
        #expect(shelf.entries.map { cell.show($0, nil); return cell.percent } == [80, nil, 20])
        #expect(TransferCenter.Job(name: "d", toPhone: true, done: 29, total: 100).percent == 29)
        #expect(TransferCenter.Job(name: "e", toPhone: true, done: 1_999_999_999, total: 2_000_000_000).percent == 99)
        center.transfers.end(going.id, isThere: true)
        center.transfers.end(coming.id, isThere: true)
        #expect(button.image === plain && button.fraction == nil && shelf.entries.allSatisfy { $0.job == nil })
    }

    @Test("The menu bar and the menu use its numbers")
    func labels() {
        let desk = DeskController(adb: nil, server: nil, locator: { PhoneLocator(adb: $0) })
        #expect(desk.transferBadge == nil && desk.transferLabel == nil)
        let job = TransferCenter.Job(name: "a.jpg", toPhone: false, done: 1_000_000, total: 2_000_000)
        desk.transfers.update(job)
        #expect(desk.transferBadge?.hasSuffix("50%") == true)
        #expect(desk.transferLabel == "a.jpg from the phone: 1 MB of 2 MB")
        desk.transfers.update(.init(name: "b", toPhone: true, total: 2_000_000))
        #expect(desk.transferBadge?.hasSuffix("25%") == true)
    }
}
