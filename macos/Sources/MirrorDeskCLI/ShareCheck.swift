import CryptoKit
import Foundation
import MirrorDesk
import MirrorLink
import MirrorRenderer

/// Drags on a real phone, with the test app of spike S4 on a display of its own (`.handoffs/s4/other.apk`, package
/// `dev.mirror.s4.other`): a file from the Mac into the app, whose bytes it checks, and the app's own drag out to the
/// Mac. Then the newest files with a small picture and the notice with the progress. Opens no window.
///
/// `onlyCopies`: text on the clipboard both ways, and nothing on a screen. It replaces the phone's clipboard. It is a
/// part of its own because Android 17 gives nobody the clipboard of a locked phone, and the rest needs a locked one.
struct ShareCheck {
    static let app = "dev.mirror.s4.other"
    let adb: AdbClient
    let server: ScrcpyServer

    func callAsFunction(onlyCopies: Bool) async throws {
        if onlyCopies { return try await copiesAlone() }
        let temporary = try await TemporaryLink.open(adb: adb, server: server) {
            try await OwnTasks(adb: adb, serial: $0).requireClosed(Self.app)
            let path = try await ProcessCommandRunner().run(adb.adbPath, ["-s", $0, "shell", "pm", "path", Self.app]).stdout
            guard path.hasPrefix("package:") else { throw CheckFailure("the test app \(Self.app) is not on the phone. Install it with adb first") }
        }
        let serial = temporary.phone.serial
        let tasks = await OwnTasks(adb: adb, serial: serial)
        var session: LinkSession?
        do {
            let player = LinkMediaPlayer(onPicture: { _, _ in }, onEvent: { _ in })
            defer { player.close() }
            let opened = try await temporary.link.openSession(OpenSession(
                session: UUID(), width: 1080, height: 2340, dpi: 420, maxFps: 60, systemBars: false, videoCodec: .h265,
                bitRate: 8_000_000, audioCodec: .none, startApp: ""), sink: player)
            session = opened
            try await run(opened, temporary.link, serial, tasks)
        } catch {
            await tasks.endAll()
            await session?.close()
            try? await temporary.remove()
            throw error
        }
        await tasks.endAll()
        await session?.close()
        try await temporary.remove()
        print("PASS: drags, recent files and progress")
    }

    private func copiesAlone() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server)
        let news = ShareNews()
        let shares = Task { for await event in temporary.link.shares { news.received(event) } }
        defer { shares.cancel() }
        do {
            _ = try await news.wait("a helper that shares") { $0.isReady ? true : nil }
            try await copies(temporary.link, news, temporary.phone.serial)
        } catch {
            try? await temporary.remove()
            throw error
        }
        try await temporary.remove()
        print("PASS: text was copied both ways")
    }

    private func run(_ session: LinkSession, _ link: PhoneLink, _ serial: String, _ tasks: OwnTasks) async throws {
        let news = ShareNews()
        let shares = Task { for await event in link.shares { news.received(event) } }
        let events = Task { for await event in session.events { news.received(event) } }
        defer { shares.cancel(); events.cancel() }
        let display = try await news.wait("the display") { $0.display }
        _ = try await news.wait("a helper that shares") { $0.isReady ? true : nil }
        _ = try await tasks.start("\(Self.app)/s4.Other", on: display)
        try await Task.sleep(for: .seconds(2))
        let front = FrontApp(adb: adb, serial: serial)
        try await front.require(Self.app, on: display)

        // Into the app
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mirror-share-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("check \(Int.random(in: 0..<100_000)).bin")
        // The bytes that the app expects.
        try Data((0..<(4 << 20)).map { UInt8(truncatingIfNeeded: $0 * 31 + ($0 >> 12)) }).write(to: file)
        let id = UUID()
        try await link.share([ShareFile(file: id, name: file.lastPathComponent, mime: "application/octet-stream", size: 4 << 20),
                              PrepareDrag(drag: 1, display: UInt32(display), files: 1)])
        _ = try await news.wait("the corner. Is the Mirror app on the phone current?") { $0.steps.contains(.ready) ? true : nil }
        try await touch(session, .down, 1, 1)
        _ = try await news.wait("the start of the drag") { $0.steps.contains(.started) ? true : nil }
        for step in 1...10 { try await touch(session, .move, 1 + step * 50, 1 + step * 100) }
        try await Task.sleep(for: .milliseconds(80))
        try await touch(session, .up, 501, 1001)
        _ = try await news.wait("an app that opens the file") { $0.wanted == id ? true : nil }
        let start = ContinuousClock.now
        _ = try await FileTransfer(over: link, for: id).send(file)
        _ = try await news.wait("a yes of the app") { $0.steps.contains(.accepted) ? true : nil }
        let log = try await wait(serial, for: "READ ")
        guard log.contains("other READ \(4 << 20) bytes, 0 wrong") else { throw CheckFailure("the app read something else: \(log)") }
        print("ok: a drag into an app, its 4 MiB there \(ContinuousClock.now - start) after it asked")

        // Out of the app
        try await front.require(Self.app, on: display)
        try await touch(session, .down, 500, 1500)
        _ = try await news.wait("the app's own drag") { $0.phoneDrags ? true : nil }
        for step in 1...10 { try await touch(session, .move, 500 - step * 40, 1500 - step * 140) }
        try await touch(session, .move, 1, 1)
        try await Task.sleep(for: .milliseconds(80))
        try await touch(session, .up, 1, 1)
        let item = try await news.wait("what the app dropped") { $0.taken }
        let place = folder.appendingPathComponent("out-\(item.name)")
        try await PhoneFetch(over: link).fetch(item, to: place)
        let count = try Data(contentsOf: place).count
        guard UInt64(count) == item.size ?? UInt64(count), count > 0 else { throw CheckFailure("\(count) bytes came of \(item.size ?? 0)") }
        print("ok: a drag out of an app, \(count) bytes of \(item.name)")

        try await recents(link, news, folder)
        try await notice(link, serial)
    }

    private func recents(_ link: PhoneLink, _ news: ShareNews, _ folder: URL) async throws {
        try await link.share([ListRecents(request: 1, most: 24)])
        let list = try await news.wait("recent files") { $0.list }
        guard list.outcome == .done, let first = news.value(\.recents).first(where: { $0.mime.hasPrefix("image/") }) else {
            throw CheckFailure("no recent files: \(list.detail)")
        }
        try await link.share([GetThumbnail(request: 2, file: first.file)])
        let picture = try await news.wait("a small picture") { $0.thumbnail }
        guard picture.jpeg.starts(with: [0xff, 0xd8]) else { throw CheckFailure("the small picture is no JPEG, \(picture.jpeg.count) bytes") }
        if let film = news.value(\.recents).first(where: { $0.mime.hasPrefix("video/") }) {
            try await link.share([GetThumbnail(request: 3, file: film.file)])
            let frame = try await news.wait("a picture of a video") { $0.thumbnail?.request == 3 ? $0.thumbnail : nil }
            guard frame.jpeg.starts(with: [0xff, 0xd8]) else { throw CheckFailure("a video has no small picture") }
            print("ok: a small picture of a video")
        }
        try await PhoneFetch(over: link).fetch(PhoneFile(first), to: folder.appendingPathComponent("recent"))
        print("ok: \(list.count) recent files, a small picture of \(picture.jpeg.count) bytes, and the whole file")
    }

    private func copies(_ link: PhoneLink, _ news: ShareNews, _ serial: String) async throws {
        // Stands in for an app on the phone.
        let app = ScrcpyControlSession(adb: adb, serial: serial, server: server)
        try await app.start()
        defer { app.stop() }
        let text = "Mirror check \(UInt32.random(in: 0..<UInt32.max)) é 你好"
        let arrived = ClipboardWaiter(session: app, want: text)
        try await link.share([WatchClipboard(on: true), SetClipboard(text: Data(text.utf8), html: Data("<b>\(text)</b>".utf8), files: 0)])
        guard await Task.detached(operation: { arrived.wait(seconds: 4) }).value else { throw CheckFailure("the Mac's text is not on the phone") }
        try await Task.sleep(for: .seconds(1))
        guard news.value(\.clipboard) == nil else { throw CheckFailure("the Mac's own text came back") }
        print("ok: a copy went to the phone and did not come back")

        let back = "Phone check \(UInt32.random(in: 0..<UInt32.max)) é 你好"
        app.send(ScrcpyControlWire.setClipboard(back))
        let clip = try await news.wait("the phone's copy") { $0.clipboard }
        guard clip.text == Data(back.utf8), clip.files == 0 else { throw CheckFailure("another text came: \(clip.text.count) bytes, \(clip.files) files") }
        print("ok: a copy came from the phone")
        try await link.share([WatchClipboard(on: false)])
        await app.finishCleanUp()
    }

    private func notice(_ link: PhoneLink, _ serial: String) async throws {
        let title = "mirror-check-\(UInt32.random(in: 0..<UInt32.max)).bin"
        try await link.share([ShowProgress(title: title, toPhone: true, done: 40, total: 100)])
        try await Task.sleep(for: .seconds(1))
        let shown = try await notices(serial)
        try await link.share([ShowProgress(title: "", toPhone: true, done: 0, total: 0)])
        try await Task.sleep(for: .seconds(1))
        guard shown.contains(title) else { throw CheckFailure("the phone shows no progress. May the Mirror app show notifications?") }
        guard try await !notices(serial).contains(title) else { throw CheckFailure("the progress stayed after its end") }
        print("ok: the phone showed the progress and took it away")
    }

    private func notices(_ serial: String) async throws -> String {
        // Only Mirror's own. Others are none of our business.
        let all = try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell", "dumpsys notification --noredact | grep -o 'mirror-check-[0-9]*.bin'; true"])
        return all.stdout
    }

    private func touch(_ session: LinkSession, _ action: ScrcpyControlEncoder.TouchAction, _ x: Int, _ y: Int) async throws {
        try await session.sendControl(ScrcpyControlEncoder.injectTouch(
            action: action, pointerId: ScrcpyControlEncoder.fingerPointerId, x: Int32(x), y: Int32(y), screenWidth: 1080, screenHeight: 2340,
            pressure: action == .up ? 0 : 1, actionButton: 0, buttons: 0))
        try await Task.sleep(for: .milliseconds(12))
    }

    private func wait(_ serial: String, for words: String) async throws -> String {
        for _ in 0..<40 {
            let out = try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "logcat", "-d", "-t", "200", "-s", "S4:I"]).stdout
            if let line = out.split(separator: "\n").last(where: { $0.contains(words) }) { return String(line) }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw CheckFailure("waited 10 s for \(words) in the app's log")
    }
}

/// The newest news about drags and copies.
final class ShareNews: @unchecked Sendable {
    struct State {
        var display: Int?
        var isReady = false
        var steps: [DragStep] = []
        var wanted: UUID?
        var phoneDrags = false
        var item: PhoneFile?
        var taken: PhoneFile?
        var recents: [RecentFile] = []
        var list: RecentList?
        var thumbnail: Thumbnail?
        var clipboard: PhoneClipboard?
    }

    private let lock = NSLock()
    private var state = State()

    func value<Value>(_ path: KeyPath<State, Value>) -> Value { lock.withLock { state[keyPath: path] } }

    func received(_ event: LinkSession.Event) {
        if case .opened(let opened) = event { lock.withLock { state.display = Int(opened.displayId) } }
    }

    func received(_ event: ShareEvent) {
        lock.withLock {
            guard case .message(let message) = event else { return state.isReady = true }
            switch message {
            case .dragState(let step): state.steps.append(step.step)
            case .wantFile(let want): state.wanted = want.file
            case .phoneDrag(let drag): state.phoneDrags = state.phoneDrags || drag.active
            case .phoneItem(let item): state.item = PhoneFile(item)
            case .phoneDragTaken: state.taken = state.item
            case .recentFile(let file): state.recents.append(file)
            case .recentList(let list): state.list = list
            case .thumbnail(let picture): state.thumbnail = picture
            case .phoneClipboard(let clip): state.clipboard = clip
            default: break
            }
        }
    }

    func wait<Value>(_ name: String, _ find: (State) -> Value?) async throws -> Value {
        for _ in 0..<800 {
            if let value = find(lock.withLock { state }) { return value }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CheckFailure("waited 8 s for \(name)")
    }
}
