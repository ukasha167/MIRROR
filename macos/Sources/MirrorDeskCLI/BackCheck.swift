import CoreVideo
import Foundation
import MirrorDesk
import MirrorLink
import MirrorRenderer

/// Swipes back in a list of apps in Settings, which animates its own way back: the picture has to change while the
/// swipe goes on, be the same again after a swipe that was taken back, and show the list at the end.
/// Opens no window. Changes nothing in the settings: it opens the page of one app and leaves it.
struct BackCheck {
    let adb: AdbClient
    let server: ScrcpyServer

    private static let app = "com.android.settings"
    /// The pages of Settings that are made with Compose. The older ones do not follow a swipe.
    /// This one lists the apps that may install others, and a tap on an app opens its page. The `$` is for the phone's shell.
    private static let component = "com.android.settings/.Settings\\$ManageExternalSourcesActivity"
    private static let action = "android.settings.MANAGE_UNKNOWN_APP_SOURCES"
    private static let older = "com.android.settings/.Settings"
    private static let size: (width: UInt16, height: UInt16) = (1080, 2340)
    /// Mean difference in brightness, of 255. Compression alone stays under 1.
    private static let same: Float = 1.5, other: Float = 4

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server) {
            try await OwnTasks(adb: adb, serial: $0).requireClosed(Self.app)
        }
        let serial = temporary.phone.serial
        let tasks = await OwnTasks(adb: adb, serial: serial)
        let last = NewestPicture()
        let player = LinkMediaPlayer(onPicture: { picture, _ in last.set(picture) }, onEvent: { _ in })
        var session: LinkSession?
        do {
            let opened = try await temporary.link.openSession(OpenSession(
                session: UUID(), width: Self.size.width, height: Self.size.height, dpi: 420, maxFps: 60, systemBars: false, videoCodec: .h265,
                bitRate: 16_000_000, audioCodec: .none, startApp: ""), sink: player)
            session = opened
            try await swipe(opened, serial, tasks, last)
        } catch {
            await end(tasks, session, player)
            try? await temporary.remove()
            throw error
        }
        await end(tasks, session, player)
        try await temporary.remove()
        print("PASS: the app follows the swipe back, stays or goes as the user lets go, and the phone says when Back leads to another screen")
    }

    private func end(_ tasks: OwnTasks, _ session: LinkSession?, _ player: LinkMediaPlayer) async {
        await tasks.endAll()
        await session?.close()
        player.close()
    }

    private func swipe(_ session: LinkSession, _ serial: String, _ tasks: OwnTasks, _ last: NewestPicture) async throws {
        let news = FieldNews()
        let events = Task { for await event in session.events { news.received(event) } }
        defer { events.cancel() }
        let display = try await news.wait("the display") { $0.display }
        let front = FrontApp(adb: adb, serial: serial)
        _ = try await tasks.start(Self.component, on: display, action: Self.action)
        // The icons come in one by one.
        try await last.rest(.milliseconds(700))
        let list = try ScrollShift.rows(of: last.picture())
        try await front.require(Self.app, on: display)
        try await tap(session)
        try await Task.sleep(for: .milliseconds(500))
        try await last.rest(.milliseconds(700))
        let page = try ScrollShift.rows(of: last.picture())
        guard Self.difference(list, page) > Self.other else { throw CheckFailure("a tap on the list opened no page") }

        try await front.require(Self.app, on: display)
        try await drag(session)
        try await last.rest(.milliseconds(300))
        let during = try Self.difference(page, ScrollShift.rows(of: last.picture()))
        try await step(session, .stop, 0.5)
        try await last.rest(.milliseconds(700))
        let after = try Self.difference(page, ScrollShift.rows(of: last.picture()))
        print("brightness: \(during) away from the page during the swipe, \(after) after it was taken back")
        guard after < Self.same else { throw CheckFailure("the page did not come back after a swipe that was taken back") }

        try await front.require(Self.app, on: display)
        try await drag(session)
        try await step(session, .end, 0.5)
        let answer = try await news.wait("the answer to the swipe") { $0.back }
        guard answer.outcome == .done else { throw CheckFailure("the phone did not go back: \(answer.detail)") }
        try await last.rest(.milliseconds(700))
        let left = try Self.difference(list, ScrollShift.rows(of: last.picture()))
        guard left < Self.same else { throw CheckFailure("the list is not back at the end of the swipe: \(left) away from it") }
        // Last, so that the rest is known also when only this fails.
        guard during > Self.same else { throw CheckFailure("the app went back, but did not follow the swipe") }
        try await screens(session, front, tasks, last, news, display)
    }

    /// An older page is a screen (activity) of its own and does not follow a swipe. The phone has to say that it is
    /// there and that Back leads to the one before: from that the Mac draws both.
    private func screens(_ session: LinkSession, _ front: FrontApp, _ tasks: OwnTasks, _ last: NewestPicture, _ news: FieldNews,
                         _ display: Int) async throws {
        let task = try await tasks.start(Self.older, on: display)
        let first = try await news.wait("the number of open screens") { $0.depth?.task == UInt32(task) ? $0.depth?.screens : nil }
        try await last.rest(.milliseconds(700))
        try await front.require(Self.app, on: display)
        try await tap(session)
        _ = try await news.wait("one more open screen after a tap") { $0.depth.flatMap { $0.task == UInt32(task) && $0.screens == first + 1 ? $0 : nil } }
        try await last.rest(.milliseconds(700))
        try await front.require(Self.app, on: display)
        try await step(session, .begin, 0.01)
        let start = ContinuousClock.now
        let target = try await news.wait("where Back leads") { $0.target?.task == UInt32(task) ? $0.target : nil }
        print("where Back leads: known after \(start.duration(to: .now))")
        try await step(session, .end, 0.5)
        guard target.previousScreen else { throw CheckFailure("Back does not lead to the screen before") }
        _ = try await news.wait("one open screen less after Back") { $0.depth.flatMap { $0.task == UInt32(task) && $0.screens == first ? $0 : nil } }
    }

    private func tap(_ session: LinkSession) async throws {
        for action in [ScrcpyControlEncoder.TouchAction.down, .up] {
            try await session.sendControl(ScrcpyControlEncoder.injectTouch(
                action: action, pointerId: ScrcpyControlEncoder.fingerPointerId, x: 540, y: 1300, screenWidth: Self.size.width,
                screenHeight: Self.size.height, pressure: action == .up ? 0 : 1, actionButton: 0, buttons: 0))
        }
    }

    /// Half way across in 0.3 s, and the fingers stay there.
    private func drag(_ session: LinkSession) async throws {
        try await step(session, .begin, 0.01)
        for index in 1...20 {
            try await Task.sleep(for: .milliseconds(15))
            try await step(session, .move, 0.025 * Double(index))
        }
    }

    private func step(_ session: LinkSession, _ action: TouchpadAction, _ progress: Double) async throws {
        try await session.trackpad(.back(BackGesture(
            action: action, fromLeft: true, x: UInt16(progress * Double(Self.size.width)), y: 1200,
            progress: UInt16(progress * 65535), goesBack: action != .stop)), old: [])
    }

    static func difference(_ one: [Float], _ two: [Float]) -> Float {
        guard one.count == two.count, !one.isEmpty else { return 255 }
        return zip(one, two).reduce(0) { $0 + abs($1.0 - $1.1) } / Float(one.count)
    }
}
