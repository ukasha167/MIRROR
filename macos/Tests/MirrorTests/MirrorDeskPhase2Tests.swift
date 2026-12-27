import Foundation
import CoreGraphics
import Testing
@testable import MirrorDesk
import MirrorRenderer

struct TrackpadScrollTests {
    let screen = CGSize(width: 1000, height: 2000)

    @Test("A trackpad scroll becomes press, drag, lift so Android can fling")
    func dragLifecycle() {
        var t = TrackpadScrollTranslator(screen: screen)
        let at = CGPoint(x: 500, y: 1000)
        #expect(t.handle(phase: .began, location: at, delta: .zero, wheelDelta: .zero) == [.touch(.down, at)])
        #expect(t.handle(phase: .changed, location: at, delta: CGVector(dx: 0, dy: 40), wheelDelta: .zero)
                == [.touch(.move, CGPoint(x: 500, y: 1040))])
        #expect(t.handle(phase: .ended, location: at, delta: .zero, wheelDelta: .zero)
                == [.touch(.up, CGPoint(x: 500, y: 1040))])
        #expect(!t.isDragging)
    }

    @Test("macOS momentum events are dropped")
    func momentumDropped() {
        var t = TrackpadScrollTranslator(screen: screen)
        #expect(t.handle(phase: .momentum, location: .zero, delta: CGVector(dx: 0, dy: 30), wheelDelta: .zero).isEmpty)
    }

    @Test("A mouse wheel still sends wheel events")
    func wheel() {
        var t = TrackpadScrollTranslator(screen: screen)
        let out = t.handle(phase: .none, location: CGPoint(x: 10, y: 10), delta: .zero, wheelDelta: CGVector(dx: 0, dy: -1))
        #expect(out == [.wheel(dx: 0, dy: -1, at: CGPoint(x: 10, y: 10))])
    }

    @Test("At the screen edge the drag lifts and presses again at its first point")
    func edgeRestart() {
        var t = TrackpadScrollTranslator(screen: screen)
        let at = CGPoint(x: 500, y: 1900)
        _ = t.handle(phase: .began, location: at, delta: .zero, wheelDelta: .zero)
        let out = t.handle(phase: .changed, location: at, delta: CGVector(dx: 0, dy: 200), wheelDelta: .zero)
        let edge = CGPoint(x: 500, y: 2000 - TrackpadScrollTranslator.edgeMargin)
        #expect(out == [.touch(.move, edge), .touch(.up, edge), .touch(.down, at)])
        #expect(t.handle(phase: .changed, location: at, delta: CGVector(dx: 0, dy: 10), wheelDelta: .zero)
                == [.touch(.move, CGPoint(x: 500, y: 1910))])
    }

    /// The drag's points for `moves`, from the middle of the screen.
    private func drag(_ moves: [CGVector]) -> [CGPoint] {
        var t = TrackpadScrollTranslator(screen: screen)
        let at = CGPoint(x: 500, y: 1000)
        _ = t.handle(phase: .began, location: at, delta: .zero, wheelDelta: .zero)
        return moves.flatMap { t.handle(phase: .changed, location: at, delta: $0, wheelDelta: .zero) }.map {
            guard case .touch(_, let point) = $0 else { return .zero }
            return point
        }
    }

    @Test("A slanted swipe stays flat, so that apps turn their pages")
    func slantedSwipe() {
        // 30 degrees.
        #expect(drag([CGVector(dx: -52, dy: 30), CGVector(dx: -52, dy: 30)]) == [CGPoint(x: 448, y: 1000), CGPoint(x: 396, y: 1000)])
        #expect(drag([CGVector(dx: 30, dy: -52)]) == [CGPoint(x: 500, y: 948)])
    }

    @Test("A diagonal drag moves both ways, for maps and photos")
    func diagonal() {
        #expect(drag([CGVector(dx: 40, dy: 40), CGVector(dx: 40, dy: 5)]) == [CGPoint(x: 540, y: 1040), CGPoint(x: 580, y: 1045)])
    }

    @Test("A drag that turns away from its axis is let go")
    func turnsAway() {
        #expect(drag([CGVector(dx: 20, dy: 0), CGVector(dx: 0, dy: 40), CGVector(dx: 5, dy: 10)])
                == [CGPoint(x: 520, y: 1000), CGPoint(x: 520, y: 1040), CGPoint(x: 525, y: 1050)])
    }

    @Test("The first pixels wait for the axis, and none is lost")
    func firstPixels() {
        #expect(drag([CGVector(dx: 3, dy: 2), CGVector(dx: 3, dy: 1), CGVector(dx: 6, dy: 1)]) == [CGPoint(x: 512, y: 1000)])
    }

    @Test("A sideways drag lifts once at the edge, so that it turns one page")
    func sideEdge() {
        var t = TrackpadScrollTranslator(screen: screen)
        let at = CGPoint(x: 100, y: 1000), edge = CGPoint(x: TrackpadScrollTranslator.edgeMargin, y: 1000)
        _ = t.handle(phase: .began, location: at, delta: .zero, wheelDelta: .zero)
        #expect(t.handle(phase: .changed, location: at, delta: CGVector(dx: -200, dy: 0), wheelDelta: .zero)
                == [.touch(.move, edge), .touch(.up, edge)])
        #expect(t.handle(phase: .changed, location: at, delta: CGVector(dx: -50, dy: 0), wheelDelta: .zero).isEmpty)
        #expect(t.handle(phase: .ended, location: at, delta: .zero, wheelDelta: .zero).isEmpty)
        #expect(t.handle(phase: .began, location: at, delta: .zero, wheelDelta: .zero) == [.touch(.down, at)])
    }

    @Test("A changed event without began starts a drag")
    func lateStart() {
        var t = TrackpadScrollTranslator(screen: screen)
        let at = CGPoint(x: 100, y: 100)
        #expect(t.handle(phase: .changed, location: at, delta: CGVector(dx: 0, dy: 5), wheelDelta: .zero) == [.touch(.down, at)])
    }
}

struct AdbSyncWireTests {
    @Test("Host requests carry a 4-digit hex length")
    func hostRequest() {
        #expect(AdbSyncWire.hostRequest("host:version") == Data("000chost:version".utf8))
    }

    @Test("SEND carries path and regular-file mode, length little-endian")
    func send() {
        let spec = "/sdcard/Download/a.txt,33188"  // 0o100644
        let data = AdbSyncWire.send(remotePath: "/sdcard/Download/a.txt")
        #expect(data.prefix(4) == Data("SEND".utf8))
        #expect(AdbSyncWire.readU32LE(data.dropFirst(4)) == UInt32(spec.utf8.count))
        #expect(data.dropFirst(8) == Data(spec.utf8))
    }

    @Test("DONE carries the mtime")
    func done() {
        #expect(AdbSyncWire.done(mtime: 0x01020304) == Data("DONE".utf8) + Data([4, 3, 2, 1]))
    }
}

/// In-memory adb server: replies from a script, records what was written.
final class ScriptedStream: AdbByteStream {
    var replies: Data
    var written = Data()
    init(replies: Data) { self.replies = replies }
    func write(_ data: Data) throws { written += data }
    func read(_ count: Int) throws -> Data {
        let out = replies.prefix(count)
        replies = replies.dropFirst(out.count)
        return Data(out)
    }
    func close() {}
}

struct AdbSyncPushTests {
    func tempFile(bytes: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("push-\(UUID().uuidString).bin")
        try Data(repeating: 7, count: bytes).write(to: url)
        return url
    }

    @Test("Push sends the file in 64 KiB chunks and reports every byte")
    func pushChunks() throws {
        let file = try tempFile(bytes: 150_000)
        defer { try? FileManager.default.removeItem(at: file) }
        let stream = ScriptedStream(replies: Data("OKAYOKAY".utf8) + Data("OKAY".utf8) + Data([0, 0, 0, 0]))
        var reports: [Int64] = []
        try AdbSyncPush(serial: "SER1", connect: { stream }).push(file, range: 0..<150_000, to: "/sdcard/a") {
            reports.append($0)
            return true
        }
        #expect(reports == [65_536, 131_072, 150_000])
        #expect(stream.written.starts(with: AdbSyncWire.hostRequest("host:transport:SER1")))
    }

    @Test("A FAIL from the phone surfaces its message")
    func pushFail() throws {
        let file = try tempFile(bytes: 10)
        defer { try? FileManager.default.removeItem(at: file) }
        let msg = "no space"
        let stream = ScriptedStream(replies: Data("OKAYOKAYFAIL".utf8) + Data([UInt8(msg.count), 0, 0, 0]) + Data(msg.utf8))
        #expect(throws: AdbSyncError.syncFailed(message: msg)) {
            try AdbSyncPush(serial: "S", connect: { stream }).push(file, range: 0..<10, to: "/sdcard/a") { _ in true }
        }
    }

    @Test("A refused transport reports adb's reason")
    func hostFail() throws {
        let file = try tempFile(bytes: 10)
        defer { try? FileManager.default.removeItem(at: file) }
        let stream = ScriptedStream(replies: Data("FAIL0010device not found".utf8))
        #expect(throws: AdbSyncError.hostRefused(service: "host:transport:S", message: "device not found")) {
            try AdbSyncPush(serial: "S", connect: { stream }).push(file, range: 0..<10, to: "/sdcard/a") { _ in true }
        }
    }

    @Test("Returning false from progress cancels")
    func cancel() throws {
        let file = try tempFile(bytes: 200_000)
        defer { try? FileManager.default.removeItem(at: file) }
        let stream = ScriptedStream(replies: Data("OKAYOKAY".utf8))
        #expect(throws: CancellationError.self) {
            try AdbSyncPush(serial: "S", connect: { stream }).push(file, range: 0..<200_000, to: "/sdcard/a") { _ in false }
        }
    }
}

struct PowerKeyWatcherTests {
    @Test("Only power key DOWN lines count")
    func parse() {
        #expect(PowerKeyWatcher.isPowerDown("/dev/input/event2: EV_KEY       KEY_POWER            DOWN"))
        #expect(!PowerKeyWatcher.isPowerDown("/dev/input/event2: EV_KEY       KEY_POWER            UP"))
        #expect(!PowerKeyWatcher.isPowerDown("/dev/input/event3: EV_KEY       KEY_VOLUMEDOWN       DOWN"))
        #expect(!PowerKeyWatcher.isPowerDown(""))
    }
}

@MainActor
struct FileDropQueueTests {
    @Test("Files go one at a time and the queue reports idle at the end")
    func sequential() async {
        let queue = FileDropQueue { url, progress in
            _ = progress(10, 10)
            return "/sdcard/Download/\(url.lastPathComponent)"
        }
        var events: [FileDropQueue.Event] = []
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.onEvent = { event in
                events.append(event)
                if event == .idle { done.resume() }
            }
            queue.enqueue([URL(fileURLWithPath: "/a.txt"), URL(fileURLWithPath: "/b.txt")])
        }
        let finished = events.compactMap { if case .finished(let name, _) = $0 { name } else { nil } }
        #expect(finished == ["a.txt", "b.txt"])
        #expect(events.last == .idle)
    }

    @Test("Several files move at the same time, no more than allowed, and never one twice at once")
    func together() async throws {
        let moving = MovingFiles()
        let queue = FileDropQueue { url, progress in
            moving.start(url)
            defer { moving.end(url) }
            _ = progress(1, 2)
            while !moving.isOpen { try await Task.sleep(for: .milliseconds(2)) }
            return "/sdcard/Download/\(url.lastPathComponent)"
        }
        queue.most = { 3 }
        var progress: Set<UUID> = [], added: [FileDropQueue.Item] = [], arrived = 0
        queue.onAdd = { added += $0 }
        queue.onProgress = { item, _, _ in progress.insert(item.id) }
        queue.onEnd = { arrived += $1 ? 1 : 0 }
        queue.enqueue(["/a", "/a", "/b", "/c", "/d"].map { URL(fileURLWithPath: $0) })
        for _ in 0..<400 where progress.count < 3 { try await Task.sleep(for: .milliseconds(5)) }
        // The second "/a" and "/d" wait.
        #expect(progress == [added[0].id, added[2].id, added[3].id])
        moving.open()
        for _ in 0..<400 where queue.isSending { try await Task.sleep(for: .milliseconds(5)) }
        #expect(arrived == 5 && moving.most == 3 && !moving.hadTwice)
    }

    @Test("Stop ends all files that move and all that wait")
    func stopSeveral() async throws {
        let queue = FileDropQueue { _, progress in
            while progress(1, 10) { try? await Task.sleep(for: .milliseconds(5)) }
            throw CancellationError()
        }
        queue.most = { 2 }
        var ended = 0, discarded = 0, isIdle = false
        queue.onEnd = { ended += $1 ? 0 : 1 }
        queue.onDiscard = { _ in discarded += 1 }
        queue.onEvent = { if $0 == .idle { isIdle = true } }
        queue.enqueue(["/a", "/b", "/c"].map { URL(fileURLWithPath: $0) })
        queue.cancelAll()
        #expect(ended == 3)
        for _ in 0..<400 where !isIdle { try await Task.sleep(for: .milliseconds(5)) }
        #expect(isIdle && discarded == 2 && ended == 3 && !queue.isSending)
    }
}

/// Counts the pushes of a test.
private final class MovingFiles: @unchecked Sendable {
    private let lock = NSLock()
    private var now: [URL] = []
    private var opened = false
    private(set) var most = 0
    private(set) var hadTwice = false
    var isOpen: Bool { lock.withLock { opened } }
    func open() { lock.withLock { opened = true } }
    func start(_ url: URL) {
        lock.withLock {
            hadTwice = hadTwice || now.contains(url)
            now.append(url)
            most = max(most, now.count)
        }
    }
    func end(_ url: URL) { lock.withLock { now.removeAll { $0 == url } } }
}

struct PhoneAppsTests {
    @Test("App list keeps names with spaces and marks system apps")
    func parse() {
        let out = """
        [server] INFO: List of apps:
         * Android System Angle           com.android.angle
         - WhatsApp Business              com.whatsapp.w4b
         * Calculator                     com.google.android.calculator
        """
        let apps = PhoneApps.parse(out)
        #expect(apps.map(\.name) == ["Android System Angle", "Calculator", "WhatsApp Business"])
        #expect(apps.first { $0.package == "com.whatsapp.w4b" }?.isSystem == false)
        #expect(apps.first { $0.package == "com.android.angle" }?.isSystem == true)
    }

    @Test("Virtual display id comes from the server's New display line")
    func displayID() {
        #expect(PhoneApps.virtualDisplayID(inServerLog: "[server] INFO: New display: 1600x1000/200 (id=27)\n") == 27)
        #expect(PhoneApps.virtualDisplayID(inServerLog: "[server] INFO: New display: 1600x1000/2") == nil)
    }

    @Test("Home starts the secondary home intent on the virtual display")
    func home() {
        let args = PhoneApps.homeArguments(serial: "S", displayId: 27)
        #expect(args.contains("--display") && args.contains("27"))
        #expect(args.last == "android.intent.category.SECONDARY_HOME")
    }

    @Test("Recent apps keep the newest first, no repeats, at most 8")
    func recent() {
        let defaults = UserDefaults(suiteName: "RecentAppsTest-\(UUID())")!
        let recent = RecentApps(defaults: defaults)
        for i in 0..<10 { recent.record("app\(i)") }
        recent.record("app5")
        #expect(recent.packages.first == "app5")
        #expect(recent.packages.count == RecentApps.limit)
        #expect(Set(recent.packages).count == recent.packages.count)
    }

    @Test("Desk mode shows Back, Home, Apps; panel-off shows the four Android keys")
    func buttons() {
        #expect(NavigationButtons.Button.forMode(desk: true) == [.back, .home, .recents, .apps])
        #expect(NavigationButtons.Button.forMode(desk: false) == [.back, .home, .recents, .notifications])
    }
}

struct QuickShareSummaryTests {
    @Test("Summary names one file, counts several, prefers shared text")
    func summary() {
        #expect(QuickShareReceiver.summary(files: ["a.jpg"], text: nil) == "a.jpg")
        #expect(QuickShareReceiver.summary(files: ["a", "b", "c"], text: nil) == "3 files")
        #expect(QuickShareReceiver.summary(files: [], text: "My bank") == "a link titled \"My bank\"")
    }

    @Test("The link prompt names the real site, not a name placed in front of it (B8)")
    func linkPrompt() throws {
        let url = try #require(URL(string: "https://google.com@evil.example/login"))
        let prompt = QuickShareReceiver.linkPrompt(url)
        #expect(prompt.title == "Open a link to evil.example?")
        #expect(prompt.detail == "https://google.com@evil.example/login")
        let long = try #require(URL(string: "https://a.example/" + String(repeating: "x", count: 5_000)))
        #expect(QuickShareReceiver.linkPrompt(long).detail.count < 400)
    }
}
