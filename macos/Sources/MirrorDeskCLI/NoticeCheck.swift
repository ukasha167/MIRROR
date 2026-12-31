import Foundation
import MirrorDesk
import MirrorLink
import MirrorRenderer

/// Notifications on a real phone, over a link without a session: the phone's list, a new notification from adb with a
/// one-time code in it, its way out and back (snoozed for two seconds), and its end from the Mac. It prints counts of
/// the owner's notifications and nothing of what they say.
struct NoticeCheck {
    let adb: AdbClient
    let server: ScrcpyServer
    /// Waits until Android has frozen the phone app, as it does after 20 quiet seconds (seen on Android 17).
    var isIdle = false
    /// A timer of the phone's Clock instead: its name, its end, Pause from the Mac, and the time that it stops at.
    var isTimer = false

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server)
        do {
            try await run(temporary.link, temporary.phone.serial, isTimer ? timer : posted)
        } catch {
            try? await temporary.remove()
            throw error
        }
        try await temporary.remove()
        print(isTimer ? "PASS: a timer has its name and its time on the Mac, and stops from there"
            : "PASS: notifications came, went, came back and were dismissed from the Mac")
    }

    private func run(_ link: PhoneLink, _ serial: String, _ check: (PhoneLink, String, NoticeNews) async throws -> Void) async throws {
        let news = NoticeNews()
        // The link may move from Wi-Fi to the cable at any time, and each connection has to ask for itself.
        let shares = Task {
            for await event in link.shares {
                news.received(event)
                if event == .connected { try? await link.share([WatchContinuity(on: true)]) }
            }
        }
        defer { shares.cancel() }
        try await news.wait("a helper that shares") { $0.isReady }
        let start = ContinuousClock.now
        try await news.wait("the end of the phone's list. Has Mirror notification access on the phone?") { $0.isListed }
        let (count, quiet) = news.counts
        print("ok: the phone listed \(count) notifications, \(quiet) of them silent, in \(ContinuousClock.now - start)")
        try await check(link, serial, news)
        try await link.share([WatchContinuity(on: false)])
    }

    private func posted(_ link: PhoneLink, _ serial: String, _ news: NoticeNews) async throws {
        // A check that failed left its notification there.
        for key in news.keys(with: "|com.android.shell|2020|mirror") { try await link.share([DismissNotification(key: key)]) }
        if isIdle { try await Task.sleep(for: .seconds(45)) }
        let tag = "mirror-check-\(Int.random(in: 0..<100_000))", code = String(Int.random(in: 100_000..<1_000_000))
        var start = ContinuousClock.now
        try await shell(serial, "cmd notification post -t 'Mirror check' \(tag) 'Your verification code is \(code)'")
        let notice = try await news.wait("the new notification") { $0.last(tag) }
        print("ok: a new one came \(ContinuousClock.now - start) after adb began to post it")
        do {
            guard OTPExtractor().extractOTP(from: notice.text)?.code == code else { throw CheckFailure("the text came without its code. Redacted: \(notice.redacted)") }
            guard !notice.icon.isEmpty else { throw CheckFailure("the notification has no icon") }

            try await shell(serial, "cmd notification snooze --for 2000 '\(notice.key)'")
            try await news.wait("its end on the phone") { $0.removed.contains(notice.key) }
            news.forget(notice.key)
            _ = try await news.wait("its return") { $0.last(tag) }
            print("ok: it went away on the phone and came back")
        } catch {
            try? await link.share([DismissNotification(key: notice.key)])
            throw error
        }
        news.forget(notice.key)
        start = .now
        try await link.share([DismissNotification(key: notice.key)])
        try await news.wait("its end from the Mac") { $0.removed.contains(notice.key) }
        guard try await !shell(serial, "cmd notification list").contains(tag) else { throw CheckFailure("the phone still shows it") }
        print("ok: dismissed from the Mac in \(ContinuousClock.now - start)")
    }

    @discardableResult func shell(_ serial: String, _ line: String) async throws -> String {
        let result = try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell", line])
        guard result.exitCode == 0 else { throw CheckFailure("the phone refused a command of the check, exit code \(result.exitCode)") }
        return result.stdout
    }
}

/// What the phone told.
final class NoticeNews: @unchecked Sendable {
    struct State {
        var isReady = false
        var isListed = false
        var notices: [PhoneNotification] = []
        var removed: Set<String> = []

        func last(_ tag: String) -> PhoneNotification? { notices.last { $0.key.contains(tag) } }
    }

    private let lock = NSLock()
    private var state = State()

    var counts: (all: Int, quiet: Int) { lock.withLock { (state.notices.count, state.notices.count(where: \.quiet)) } }

    func keys(with tag: String) -> [String] { lock.withLock { state.notices.map(\.key).filter { $0.contains(tag) } } }

    func forget(_ key: String) {
        lock.withLock {
            state.notices.removeAll { $0.key == key }
            state.removed.remove(key)
        }
    }

    func received(_ event: ShareEvent) {
        lock.withLock {
            guard case .message(let message) = event else { return state.isReady = true }
            switch message {
            case .phoneNotification(let notice): state.notices.append(notice)
            case .notificationRemoved(let gone): state.removed.insert(gone.key)
            case .nowPlaying: state.isListed = true
            default: break
            }
        }
    }

    func wait(_ name: String, _ isTrue: (State) -> Bool) async throws { _ = try await wait(name) { isTrue($0) ? true : nil } }

    func wait<Value>(_ name: String, _ find: (State) -> Value?) async throws -> Value {
        for _ in 0..<1_000 {
            if let value = find(lock.withLock { state }) { return value }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CheckFailure("10 s without \(name)")
    }
}
