import CoreImage
import CoreVideo
import Foundation
import ImageIO
import MirrorDesk
import MirrorRenderer
import UniformTypeIdentifiers

/// The Mac's own Home on a real phone that stays locked: the list of apps, their icons and shape, an app that opens
/// from its icon for the first and the second time, the way Home, and the App Switcher from Home. The window stays
/// off the screen, and its Home is a new one, not the user's. Starts its own Calculator. Needs the cable. About 30 s.
///
/// The pictures in `folder` show the apps of the phone's owner. Do not share them.
@MainActor
struct LaunchCheck {
    let adb: AdbClient
    let server: ScrcpyServer
    let folder: URL?

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server) { @MainActor [adb] in
            try await OwnTasks(adb: adb, serial: $0).requireClosed(Calculator.package)
        }
        let tasks = OwnTasks(adb: adb, serial: temporary.phone.serial)
        let window = MirrorWindowController(
            phone: temporary.phone, adbPath: adb.adbPath, serverPath: server.path, mode: .defaultDesk, phoneShape: true,
            phoneSize: await temporary.screen(), isMain: true, session: LinkWindowSession(link: temporary.link))
        window.onStatus = { print("note: \($0)") }
        do {
            window.phoneLearned(try await temporary.service.look(serial: temporary.phone.serial), dpi: await temporary.dpi())
            try await run(window, tasks)
        } catch {
            await tasks.endAll()
            window.close()
            try? await Task.sleep(for: .seconds(1))
            try? await temporary.remove()
            throw error
        }
        await tasks.endAll()
        window.close()
        let isLeft = try await !tasks.left().isEmpty
        try await Task.sleep(for: .seconds(1))
        try await temporary.remove()
        if isLeft { throw CheckFailure("Calculator still runs") }
        print("PASS: Home on the Mac knows the phone's apps, opens one and gets it back")
    }

    private func run(_ window: MirrorWindowController, _ tasks: OwnTasks) async throws {
        window.startHidden()
        try await wait("the window is live") { window.isLive && window.shownDisplay != nil }
        guard let display = window.shownDisplay else { throw CheckFailure("the phone named no display") }
        let start = ContinuousClock.now
        try await wait("the phone's list of apps") { window.homeFacts != nil }
        let listed = ms(.now - start)
        try await wait("all icons", seconds: 30) { window.homeFacts.map { $0.icons == $0.apps && $0.colours > 0 } ?? false }
        guard let facts = window.homeFacts, facts.apps > 0 else { throw CheckFailure("the phone has no apps") }
        print("ok: \(facts.apps) apps after \(listed) ms, all icons after \(ms(.now - start)) ms, \(facts.colours) start colours, corner \(facts.iconCorner)")
        guard facts.iconCorner > 0 else { throw CheckFailure("the phone did not say what shape its icons have") }
        guard let removable = await window.removableApps(package: Calculator.package) else { throw CheckFailure("the phone did not say which apps can be uninstalled") }
        guard removable.count > 0, removable.count < facts.apps else { throw CheckFailure("\(removable.count) of \(facts.apps) apps can be uninstalled") }
        print("ok: \(removable.count) of \(facts.apps) apps can be uninstalled, Calculator \(removable.isRemovable ? "too" : "not"). None was")
        try save(window.drawHome(list: false), "home")
        try save(window.drawHome(list: true), "list")

        try await open(window, "first")
        try await tasks.note(Calculator.package, on: display)
        try await tasks.expect(Calculator.package, on: display, "after its icon")
        window.pressHome()
        guard window.isOnHome else { throw CheckFailure("the Home button left the app in the window") }
        try await wait("the phone's Home under it") { window.frontApp?.task == 0 }
        print("ok: Home")
        try await Task.sleep(for: .seconds(2))
        guard window.isOnHome else { throw CheckFailure("the app came back by itself") }
        try await open(window, "second", isKnown: true)
        try await keepsKeyboard(tasks.serial, on: display)

        for turn in 1...4 {
            window.pressHome()
            try await wait("the phone's Home under it") { window.frontApp?.task == 0 }
            window.holdBar()
            try await wait("the App Switcher from Home") { window.seenCards?.contains { $0.package == Calculator.package && $0.picture != nil } ?? false }
            guard let card = window.seenCards?.first(where: { $0.package == Calculator.package }) else { return }
            window.chooseCard(task: card.task)
            try await shown(window, "card-\(turn)", isKnown: true)
        }
        // From the phone's own screen it takes another way.
        for turn in 1...4 {
            window.pressOpenOnPhone()
            try await wait("the phone's Home after the app left") { window.frontApp?.task == 0 }
            try await Task.sleep(for: .seconds(1))
            window.pressRecents()
            try await wait("the phone's app in the App Switcher") { window.seenCards?.contains { $0.package == Calculator.package && !$0.isWaiting } ?? false }
            guard let card = window.seenCards?.first(where: { $0.package == Calculator.package }) else { return }
            window.chooseCard(task: card.task)
            try await shown(window, "from-phone-\(turn)", isKnown: true)
        }
        print("ok: the bar held on Home opens the App Switcher, and a card opens its app")
    }

    private func open(_ window: MirrorWindowController, _ name: String, isKnown: Bool = false) async throws {
        guard window.openFromHome(package: Calculator.package) else { throw CheckFailure("Home does not know Calculator") }
        try await shown(window, name, isKnown: isKnown)
    }

    /// Waits for the live picture, and saves the first one and the one half a second later. An app that ran already
    /// (`isKnown`) must be there at once, without Android's own animation around it.
    private func shown(_ window: MirrorWindowController, _ name: String, isKnown: Bool) async throws {
        let start = ContinuousClock.now
        var front: Int?, picture: Int?
        while !window.showsApp {
            if let state = window.launching {
                if state.isInFront, front == nil { front = ms(.now - start) }
                if state.hasPicture, picture == nil { picture = ms(.now - start) }
            } else if window.isOnHome {
                throw CheckFailure("\(name): the app did not open")
            }
            guard .now - start < .seconds(9) else { throw CheckFailure("\(name): no picture of the app") }
            try await Task.sleep(for: .milliseconds(2))
        }
        let done = ms(.now - start)
        let first = window.picture.flatMap { PictureSample($0) }
        try save(window.picture, "\(name)-at-first")
        try await Task.sleep(for: .milliseconds(500))
        try save(window.picture, "\(name)-later")
        guard let first, let later = window.picture.flatMap({ PictureSample($0) }) else { throw CheckFailure("\(name): no picture") }
        let change = later.change(from: first)
        // A cursor blinks.
        if isKnown, change > 0.05 { throw CheckFailure("\(name): the first picture was not the app at rest, \(Int(change * 100))% changed") }
        let times = "in front \(front.map { "\($0) ms" } ?? "with the picture"), new picture \(picture.map { "\($0) ms" } ?? "not seen before the limit")"
        print("ok: \(name): live after \(done) ms (\(times))")
    }

    private func wait(_ what: String, seconds: Double = 10, _ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        while !condition() {
            guard .now < end else { throw CheckFailure("waited too long for: \(what)") }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func ms(_ time: Duration) -> Int { Int(time / .milliseconds(1)) }

    private func save(_ picture: CVPixelBuffer?, _ name: String) throws {
        guard let folder, let picture else { return }
        try CIContext().writePNGRepresentation(of: CIImage(cvPixelBuffer: picture), to: folder.appendingPathComponent("\(name).png"),
                                               format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
    }

    private func save(_ image: CGImage?, _ name: String) throws {
        guard let folder else { return }
        guard let image, let file = CGImageDestinationCreateWithURL(folder.appendingPathComponent("\(name).png") as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CheckFailure("could not draw \(name)") }
        CGImageDestinationAddImage(file, image, nil)
        CGImageDestinationFinalize(file)
    }
}
