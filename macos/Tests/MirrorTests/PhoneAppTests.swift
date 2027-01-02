import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// What the user does in Mirror's app on the phone, and what the Mac makes of it.
@Suite("The app on the phone", .timeLimit(.minutes(1)))
@MainActor
struct PhoneAppTests {
    private let phone: LinkFakePhone
    private let link: PhoneLink
    private let wifi = LinkTestFinder(.lastAddress)
    private let folder: TestFolder
    private let center = ShareCenter(transfers: TransferCenter())
    private let pasteboard = NSPasteboard(name: .init("mirror-test-\(UUID().uuidString)"))
    private let gifts: PhoneGifts
    private let notices = LinkBox<[PhoneGifts.Notice]>([])

    init() throws {
        let mac = try MacIdentity()
        phone = try LinkFakePhone(mac: mac, quiet: true)
        folder = try TestFolder()
        let store = MemoryPairingStore(identity: mac, phone: PairedPhone(serial: "SER1", model: "", certificate: phone.identity.certificate, port: 1))
        link = PhoneLink(store: store, finders: [wifi], triggers: [LinkTestTrigger()], build: "test")
        gifts = PhoneGifts(center, folder: folder.url, pasteboard: pasteboard)
        center.phoneName = { "Pixel" }
        gifts.tell = { [notices] notice in notices.edit { $0.append(notice) } }
        center.onGift = { [gifts] items in Task { await gifts.received(items) } }
    }

    private func start() async throws {
        wifi.paths.value = [try await phone.addPath()]
        center.onReady = { [center] in center.send([AboutMac(name: "Air")]) }
        center.link = link
        try await link.start()
        let heard = await linkEventually { [phone] in await phone.count(LinkMessageType.aboutMac) == 1 }
        #expect(heard)
    }

    @Test("Files from the share sheet land in Downloads, beside older ones, and one notification says so")
    func files() async throws {
        try await start()
        try folder.write("a.jpg", Data([9]))
        let (first, second) = (UUID(), UUID())
        await phone.changeFiles { $0.offered[first] = Data([1, 2]); $0.offered[second] = Data([3]) }
        await phone.share([
            PhoneItem(file: first, name: "a.jpg", mime: "image/jpeg", size: 2),
            PhoneItem(file: second, name: "../b.txt", mime: "text/plain", size: 1), PhoneGives(files: 2, text: Data()),
        ])
        #expect(await mainEventually { notices.value.count == 1 })
        #expect(notices.value == [.init(title: "2 files", text: "From Pixel, in Downloads", click: .show(folder.url.appendingPathComponent("a (1).jpg")))])
        #expect(try Data(contentsOf: folder.url.appendingPathComponent("a.jpg")) == Data([9]))
        #expect(try Data(contentsOf: folder.url.appendingPathComponent("a (1).jpg")) == Data([1, 2]))
        #expect(try Data(contentsOf: folder.url.appendingPathComponent("b.txt")) == Data([3]))
    }

    @Test("A file that does not come is told")
    func missing() async throws {
        try await start()
        await phone.share([PhoneItem(file: UUID(), name: "a.jpg", mime: "", size: 2), PhoneGives(files: 1, text: Data())])
        #expect(await mainEventually { notices.value.first?.title == "A file from Pixel did not arrive" })
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path).isEmpty)
    }

    @Test("A text goes to the clipboard. A link opens only after a click, and only a web address counts as one.")
    func text() async throws {
        await gifts.received(.init(text: "https://example.com/a"))
        #expect(pasteboard.string(forType: .string) == "https://example.com/a")
        #expect(notices.value == [.init(title: "Link from Pixel", text: "https://example.com/a", click: .open(URL(string: "https://example.com/a")!))])
        for other in ["file:///etc/passwd", "javascript:alert(1)", "ssh://host", "see https://example.com", "http:", "hello"] {
            #expect(PhoneGifts.link(other) == nil, "\(other)")
        }
        await gifts.received(.init(text: "hello"))
        #expect(notices.value.last == .init(title: "Copied from Pixel", text: "hello"))
        #expect(GiftNotice.click(on: ["mirror.gift.open": "file:///etc/passwd"]) == .nothing && GiftNotice.click(on: ["mirror.key": "x"]) == .nothing)
    }

    @Test("Disconnect on the phone pauses the Mac until its user asks")
    func disconnect() {
        let dock = DockController(desk: DeskController(adb: nil, server: nil, locator: { PhoneLocator(adb: $0) }), connector: PhoneConnector(looks: SavedLook(folder: folder.url), addresses: PhoneConnectorTests.Addresses()))
        dock.connector.change { $0.phone = "Pixel"; $0.isReachable = true }
        let window = dock.makeWindow()
        #expect(dock.connector.wantsSession)
        window.received(.stoppedOnPhone)
        window.received(.ended("test"))
        #expect(!dock.connector.wantsSession && dock.connector.screen?.text == "The phone disconnected this Mac.")
        dock.resumeFromPause()
        #expect(dock.connector.wantsSession)
    }

    @Test("Forget on the phone makes the Mac forget the phone")
    func forget() async {
        let dock = DockController(desk: DeskController(adb: nil, server: nil, locator: { PhoneLocator(adb: $0) }), connector: PhoneConnector(looks: SavedLook(folder: folder.url), addresses: PhoneConnectorTests.Addresses()))
        dock.connector.change { $0.phone = "Pixel" }
        dock.desk.share.received(.message(.phoneForgets(PhoneForgets())))
        #expect(await mainEventually { dock.connector.facts.phone == nil })
    }
}
