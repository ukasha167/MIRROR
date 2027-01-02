import AppKit
import MirrorDesk
import MirrorLink
import Synchronization

// Opens one native mirror window without the menu bar app, for hand checks.
//
//   swift run mirror-window         panel-off mirror
//   swift run mirror-window desk    desk mode
//   swift run mirror-window app <package>   one app on its own display
//   swift run mirror-window link phone      a display in the phone's shape over the new link. Needs the cable.
//   swift run mirror-window link desk       desk mode or an app over it.
//   swift run mirror-window link app <package>   It replaces the phone's pairing and deletes it at the end.
//   swift run mirror-window screens <folder> [wallpaper.jpg]   shows and saves each state of the Dock app's
//                                   window. Needs no phone. The pictures show some of the desktop around it.
//   swift run mirror-window home <folder> [wallpaper.jpg]      the same for Home, a folder and the app list
//   swift run mirror-window replay <file>   plays the times that `mirror-desk frames-check` saved into a small
//                                   window, and counts what this Mac's screen shows. Needs no phone.
//   swift run mirror-window fake <port> <keys>   the window on a stand-in phone. scripts/perf/fake-phone.sh starts both.
//
// main is synchronous on purpose. NSApplication.run() inside async top-level code blocks the
// main actor, and the window's session tasks never start.

func fail(_ message: String) -> Never {
    fputs("FAIL: \(message)\n", stderr)
    exit(1)
}

/// Runs async setup to completion before the app loop starts.
func blocking<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) -> T {
    let semaphore = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var result: Result<T, Error>!
    Task.detached {
        do { result = .success(try await work()) } catch { result = .failure(error) }
        semaphore.signal()
    }
    semaphore.wait()
    do { return try result.get() } catch { fail("\(error)") }
}

if let kind = CommandLine.arguments.dropFirst().first, ["screens", "home", "controls"].contains(kind) {
    // Options for AppKit may follow, such as -AppleLanguages "(ur)".
    let paths = CommandLine.arguments.dropFirst(2).prefix { !$0.hasPrefix("-") }.map { URL(fileURLWithPath: $0) }
    guard let folder = paths.first else { fail("usage: mirror-window screens|home|controls <folder> [wallpaper.jpg]") }
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let gallery = ScreenGallery(folder: folder, wallpaper: paths.dropFirst().first)
    Task { @MainActor in
        do { if kind == "home" { try await gallery.runHome() } else if kind == "controls" { try await gallery.runControls() } else { try await gallery.run() } } catch { fail("\(error)") }
        exit(0)
    }
    app.run()
}

if CommandLine.arguments.dropFirst().first == "replay" {
    guard let path = CommandLine.arguments.dropFirst(2).first else { fail("usage: mirror-window replay <file>") }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
        do { try await ReplayCheck(file: URL(fileURLWithPath: path))() } catch { fail("\(error)") }
        exit(0)
    }
    app.run()
}

if CommandLine.arguments.dropFirst().first == "fake" {
    let given = CommandLine.arguments.dropFirst(2)
    guard given.count == 2, let port = given.first.flatMap({ UInt16($0) }), let keys = given.last else { fail("usage: mirror-window fake <port> <keys>") }
    let fake = FakePhoneWindow(port: port, keys: URL(fileURLWithPath: keys, isDirectory: true))
    let link = blocking { try await fake.link() }
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let window = fake.open(link)
    countFrames(of: window)
    window.show()
    app.run()
}

let (adbPath, phone, serverPath) = blocking { () async throws -> (String, PhoneEndpoint, String) in
    let adb = AdbClient(adbPath: try ToolLocator.find("adb"))
    guard let server = ScrcpyServer.locate() else { fail("no scrcpy-server; run make scrcpy-server") }
    return (adb.adbPath, try await PhoneLocator(adb: adb).locate(), server.path)
}

var args = Array(CommandLine.arguments.dropFirst())
let usesLink = args.first == "link"
if usesLink { args.removeFirst() }
if usesLink, !["phone", "desk", "app"].contains(args.first) { fail("usage: mirror-window link phone | link desk | link app <package>") }
let temporary: TemporaryLink? = !usesLink ? nil : blocking {
    guard let server = ScrcpyServer.locate() else { fail("no scrcpy-server; run make scrcpy-server") }
    return try await TemporaryLink.open(adb: AdbClient(adbPath: try ToolLocator.find("adb")), server: server)
}

let phoneSize: CGSize? = temporary.flatMap { link in blocking { await link.screen() } }

let frames = Atomic<Int>(0)

/// Prints "frames <seconds> <count so far>" once a second, for scripts/perf.sh.
@MainActor func countFrames(of window: MirrorWindowController) {
    window.onFrame = { frames.add(1, ordering: .relaxed) }
    Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
        fputs("frames \(ProcessInfo.processInfo.systemUptime) \(frames.load(ordering: .relaxed))\n", stderr)
    }
}

/// Keeps the window running while the phone comes and goes, and takes the link off the phone after
/// the window closed. Ctrl-C and `kill` close the window too.
@MainActor func serve(_ window: MirrorWindowController, over temporary: TemporaryLink) -> [any DispatchSourceSignal] {
    var linkIsReady = true
    window.onLost = { if linkIsReady { window.restartIfLost() } }
    Task {
        for await state in temporary.link.states {
            linkIsReady = state == .ready
            if linkIsReady { window.restartIfLost() }
        }
    }
    window.onClose = {
        Task {
            do { try await temporary.remove() } catch { fail("the link is still on the phone: \(error)") }
            exit(0)
        }
    }
    return [SIGTERM, SIGINT, SIGHUP].map { number in
        signal(number) { _ in }
        let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { window.close() } }
        source.resume()
        return source
    }
}

let soloApp = args.first == "app" && args.count > 1 ? PhoneApp(name: args[1], package: args[1], isSystem: false) : nil
let isPhone = usesLink && args.first == "phone"
let mode: MirrorMode = args.first == "desk" || isPhone || soloApp != nil ? .defaultDesk : .panelOff
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = MainActor.assumeIsolated {
    let window = MirrorWindowController(phone: phone, adbPath: adbPath, serverPath: serverPath, mode: mode, app: soloApp,
                                        phoneShape: isPhone, phoneSize: phoneSize, session: temporary.map { LinkWindowSession(link: $0.link) })
    window.onStatus = { fputs("\($0)\n", stderr) }
    window.onClose = { exit(0) }
    if ProcessInfo.processInfo.environment["MIRROR_COUNT_FRAMES"] != nil { countFrames(of: window) }
    // No menu bar app here, so a lost stream retries on the endpoint it started with.
    window.onLost = { window.use(phone) }
    let signals = temporary.map { serve(window, over: $0) }
    window.show()
    return (window, signals)
}
app.run()
withExtendedLifetime(window) {}
