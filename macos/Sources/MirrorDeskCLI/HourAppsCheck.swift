import Foundation
import MirrorDesk
import MirrorRenderer

/// Opens, scrolls and closes 20 common apps in turn for an hour while the phone stays locked (gate of M2). It only
/// scrolls, and never taps. An app that is open on the phone already is left alone. The window stays off the screen.
@MainActor
struct HourAppsCheck {
    let adb: AdbClient
    let server: ScrcpyServer
    let minutes: Int

    nonisolated static let most = 20
    /// The first `most` of these that the phone has.
    nonisolated static let packages = [
        "com.android.settings", "com.android.chrome", "com.google.android.youtube", "com.google.android.apps.youtube.music",
        "com.google.android.apps.maps", "com.google.android.gm", "com.google.android.calendar", "com.google.android.apps.photos",
        "com.google.android.keep", "com.google.android.deskclock", "com.google.android.contacts", "com.google.android.apps.messaging",
        "com.google.android.apps.docs", "com.google.android.apps.nbu.files", "com.google.android.apps.translate", "com.android.vending",
        "com.google.android.calculator", "com.google.android.apps.weather", "com.whatsapp", "com.instagram.android", "com.facebook.katana",
        "com.spotify.music", "com.linkedin.android", "com.twitter.android", "com.reddit.frontpage", "org.telegram.messenger", "com.netflix.mediaclient",
    ]

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server)
        let window = MirrorWindowController(
            phone: temporary.phone, adbPath: adb.adbPath, serverPath: server.path, mode: .defaultDesk, phoneShape: true,
            phoneSize: await temporary.screen(), isMain: true, session: LinkWindowSession(link: temporary.link))
        var report = HourReport(), problem: (any Error)?
        do {
            window.phoneLearned(try await temporary.service.look(serial: temporary.phone.serial), dpi: await temporary.dpi())
            window.startHidden()
            try await wait("the window is live", 15) { window.isLive && window.shownDisplay != nil }
            try await wait("the phone's list of apps", 15) { window.homeFacts != nil }
            try await run(window, temporary.phone.serial, &report)
        } catch { problem = error }
        window.close()
        try? await Task.sleep(for: .seconds(1))
        try await temporary.remove()
        print(report.text)
        if let problem { throw problem }
        guard report.problems.isEmpty else { throw CheckFailure("\(report.problems.count) openings went wrong") }
        print("PASS: \(report.runs.count) apps opened, scrolled and closed for \(minutes) min with the phone locked")
    }

    private func run(_ window: MirrorWindowController, _ serial: String, _ report: inout HourReport) async throws {
        let listed = try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell", "pm", "list", "packages"]).stdout
        let installed = Set(listed.split(whereSeparator: \.isWhitespace).map { $0.replacingOccurrences(of: "package:", with: "") })
        let apps = Self.packages.filter(installed.contains).prefix(Self.most)
        print("\(apps.count) apps, \(minutes) min")
        guard !apps.isEmpty else { throw CheckFailure("the phone has none of the apps") }
        let start = ContinuousClock.now, end = start + .seconds(minutes * 60)
        while .now < end {
            var used = 0
            for app in apps where .now < end {
                guard try await isLocked(serial) else { throw CheckFailure("somebody unlocked the phone, so the run ended after \(HourCheck.time(since: start))") }
                let tasks = OwnTasks(adb: adb, serial: serial)
                guard (try? await tasks.requireClosed(app)) != nil else {
                    print("\(HourCheck.time(since: start)) skipped \(app): it is open on the phone")
                    continue
                }
                used += 1
                do {
                    try await use(app, window, tasks)
                    report.passed(app)
                } catch {
                    report.failed(app, describe(error))
                    print("\(HourCheck.time(since: start)) FAIL \(app): \(describe(error))")
                }
                window.pressHome()
                try? await wait("Home", 5) { window.isOnHome }
                await tasks.endAll()
                guard window.isLive else { throw CheckFailure("the window lost the phone after \(app)") }
            }
            guard used > 0 else { throw CheckFailure("every app is open on the phone. Close them there, then run this again.") }
        }
    }

    private func use(_ app: String, _ window: MirrorWindowController, _ tasks: OwnTasks) async throws {
        guard window.openFromHome(package: app) else { throw CheckFailure("Home does not know it") }
        guard let display = window.shownDisplay else { throw CheckFailure("the phone named no display") }
        try await tasks.note(app, on: display)
        try await wait("a picture of it", 10) { window.showsApp }
        try await Task.sleep(for: .seconds(2))
        let size = window.pictureSize, front = FrontApp(adb: adb, serial: tasks.serial)
        let (x, low, high) = (Int(size.width / 2), Int(size.height * 0.7), Int(size.height * 0.35))
        for (from, to) in [(low, high), (low, high), (high, low), (low, high)] {
            try await front.require(app, on: display)
            _ = try await ProcessCommandRunner().run(adb.adbPath, ["-s", tasks.serial, "shell", "input -d \(display) swipe \(x) \(from) \(x) \(to) 400"])
            try await Task.sleep(for: .seconds(1))
        }
        guard window.isLive, window.picture != nil else { throw CheckFailure("the picture went away while it was used") }
    }

    private func isLocked(_ serial: String) async throws -> Bool {
        try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell", KeptPairing.isLocked]).exitCode == 0
    }

    private func wait(_ what: String, _ seconds: Double, _ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        while !condition() {
            guard .now < end else { throw CheckFailure("waited \(Int(seconds)) s for \(what)") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
