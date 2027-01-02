import Foundation
import MirrorDesk
import MirrorLink
import MirrorRenderer

// Scripted checks against a real phone. Each command prints PASS or FAIL and exits 0 or 1.
// A check that opens an app refuses while that app is open on the phone, and ends its own at the end.
//
//   swift run mirror-desk locate              find the phone; changes nothing on it
//   swift run mirror-desk clipboard-roundtrip phone clipboard both ways, Mac pasteboard untouched
//   swift run mirror-desk stream-check [desk [package]]  native decoder gets frames for 5 s;
//                                             with a package, it opens on the virtual display
//   swift run mirror-desk session-check       parallel sessions, no leftovers, orphans exit
//   swift run mirror-desk latency-check       touch to first changed frame, 40 presses in Calculator;
//                                             MIRROR_SERIAL picks the connection
//   swift run mirror-desk latency-check link [wifi]  the same over the new link; needs the cable
//   swift run mirror-desk link-check          the new link: pair, touch, lose and resume, move
//                                             between USB and Wi-Fi, leave nothing behind
//                                             (every check over the link puts the phone's pairing aside
//                                             and back; quit Mirror first and lock the phone)
//   swift run mirror-desk hour-check networks [minutes] [seed]  random network events for an hour, each followed by a
//                                             touch. Turns the phone's Wi-Fi off for 8 s at times
//   swift run mirror-desk hour-check apps [minutes]  opens, scrolls and closes 20 common apps for an hour, phone locked.
//                                             scripts/hour-check.sh runs both with a log
//   swift run mirror-desk usb-reset-check     resets the phone's USB port as the Dock app does, and waits until
//                                             adb lists the phone again. Cuts USB for a second.
//   swift run mirror-desk home-check [folder] Mirror Home over the new link: open, find and touch
//                                             an app, Home, Back. Saves pictures in the folder.
//   swift run mirror-desk launch-check [folder]  the Mac's own Home over the new link: apps, icons, open
//                                             Calculator from its icon, Home, App Switcher
//   swift run mirror-desk switcher-check [folder]  the App Switcher over the new link, with Calculator
//                                             and Clock: list, pictures, switch, end, close the window
//   swift run mirror-desk turn-check               the same window turns with its display and back
//   swift run mirror-desk resize-check [folder]  the phone-shaped window over the new link: tablet and
//                                             desktop width, back, smaller. Saves pictures in the folder.
//   swift run mirror-desk quick-check            Quick Settings: Wi-Fi is known, and the phone follows both sliders
//   swift run mirror-desk screen-check [folder]  space for the bars, status, app in front, Back on a hidden
//                                             screen, open on the phone. Uses Settings, Calculator, Clock and,
//                                             if it is closed, a private tab of Chrome.
//   swift run mirror-desk frames-check [wifi] [60|120] [seconds]  missed frames while Settings scrolls
//                                             over the new link, 20 s if not given.
//                                             MIRROR_FRAMES_FILE=<file> saves the times of each picture
//   swift run mirror-desk fling-check [wifi]  the same fling by a finger on the phone and by the Mac's touchpad
//                                             events, in Settings: the list has to go as far
//   swift run mirror-desk scroll-check [wifi|mac] [lumped] [rate] [gesture file]  how evenly a list moves under the trackpad, in a real
//                                             window that has to stay in front. mac: a list of this program, without a phone.
//                                             lumped: with a fault that it has to find. MIRROR_SCROLL_FILE=<file> saves the numbers
//   swift run mirror-desk scroll-record <file> [seconds]  notes how you scroll, as a gesture file. Needs no phone
//   swift run mirror-desk type-check [wifi]   Urdu, emoji, accents, Pinyin, 100 words, held keys and long presses, in the
//                                             search field of Settings. Needs the current Mirror app on the phone
//   swift run mirror-desk type-check moves    the same field, typed into while the session goes from USB to Wi-Fi
//                                             and back: every key has to arrive once and in order
//   swift run mirror-desk back-check          swipes back in Settings: the app has to follow the swipe, stay when
//                                             it is taken back, and go back at its end
//   swift run mirror-desk snapshot <component> <png> [WxH/DPI [bars]]  picture of one activity on a virtual display
//   swift run mirror-desk files-check [wifi] [gate]  a file and a folder over the new link, with three broken
//                                             connections: speed and every hash. gate sends 5 GB in 10,000 files
//   swift run mirror-desk share-check         drags into and out of a test app, recent files, and progress over the link. copies: the clipboard, with the phone unlocked
//   swift run mirror-desk notice-check        notifications without a session: the phone's list, a new one, its end from
//                                             either side. Posts one from adb and takes it away.
//                                             idle: after 45 quiet seconds, when Android has frozen the app
//                                             timer: a timer of the Clock and its Pause button. The timer stays, paused
//   swift run mirror-desk seek-check          moves the song that is paused on the phone, and puts it back
//   swift run mirror-desk call-check          during a call on the phone: both voices over the link for four seconds
//   swift run mirror-desk push <file>         resumable push to Download/ with progress
//   swift run mirror-desk companion [apk]     install (with an apk) and set up the phone app
//                                             that turns Wireless debugging on after a reboot

let usage = "usage: mirror-desk locate | clipboard-roundtrip | stream-check [desk [package]] | session-check | latency-check [link [wifi]] | link-check | hour-check networks|apps [minutes] [seed] | usb-reset-check | home-check [folder] | launch-check [folder] | switcher-check [folder] | resize-check [folder] | turn-check | screen-check [folder] | quick-check | frames-check [wifi] [60|120] [seconds] | fling-check [wifi] | scroll-check [wifi|mac] [lumped] [rate] [gesture file] | scroll-record <file> [seconds] | type-check [wifi|moves] | back-check | snapshot <component> <png> [WxH/DPI [bars]] | files-check [wifi] [gate] | share-check [copies] | notice-check [idle|timer] | seek-check | call-check | push <file> | companion [apk]"

func fail(_ message: String) -> Never {
    print("FAIL: \(message)")
    exit(1)
}

/// The words for the user when the error has some.
func describe(_ error: any Error) -> String { (error as? any LocalizedError)?.errorDescription ?? "\(error)" }

func makeAdb() -> AdbClient {
    do { return AdbClient(adbPath: try ToolLocator.find("adb")) } catch { fail("\(error)") }
}

func makeServer() -> ScrcpyServer {
    guard let server = ScrcpyServer.locate() else {
        fail("no scrcpy-server-v\(ScrcpyStreamClient.serverProtocolVersion); run make scrcpy-server")
    }
    return server
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "push":
    guard let path = args.dropFirst().first else { fail(usage) }
    // MIRROR_SERIAL picks a transport; MIRROR_STOP_AT=<percent> stops there, as a pulled cable
    // would, so a second run can show the resume.
    let env = ProcessInfo.processInfo.environment
    let serial: String
    if let forced = env["MIRROR_SERIAL"] {
        serial = forced
    } else {
        do { serial = try await PhoneLocator(adb: makeAdb()).locate().serial } catch { fail("\(error)") }
    }
    let stopAt = env["MIRROR_STOP_AT"].flatMap(Int.init) ?? 101
    let started = Date()
    var lastPercent = -1
    do {
        let push = AdbResumablePush(sync: AdbSyncPush(serial: serial))
        let remote = try push.push(URL(fileURLWithPath: path)) { sent, total in
            let percent = total > 0 ? Int(sent * 100 / total) : 100
            if percent / 10 != lastPercent / 10 { print("\(percent)%"); lastPercent = percent }
            return percent < stopAt
        }
        let seconds = Date().timeIntervalSince(started)
        print("PASS: \(remote) in \(String(format: "%.1f", seconds)) s via \(serial)")
    } catch { fail("\(error)") }

case "stream-check":
    let adb = makeAdb()
    let server = makeServer()
    do {
        try await StreamCheck(adb: adb, server: server, phone: PhoneLocator(adb: adb).locate(),
                              mode: args.dropFirst().first == "desk" ? .defaultDesk : .panelOff, package: args.dropFirst(2).first)()
    } catch { fail("\(error)") }

case "session-check":
    let adb = makeAdb()
    let server = makeServer()
    do {
        try await SessionCheck(adb: adb, server: server, phone: PhoneLocator(adb: adb).locate())()
    } catch { fail("\(error)") }

case "usb-reset-check":
    await usbResetCheck(AdbServer(adbPath: makeAdb().adbPath))

case "files-check":
    let adb = makeAdb()
    let check = FilesCheck(adb: adb, server: makeServer(), isWifi: args.contains("wifi"),
                           size: args.contains("gate") ? .gate : args.contains("wifi") ? .wifi : .init())
    await KeptPairing(adb: adb).around { try await check() }

case "share-check":
    let adb = makeAdb()
    await KeptPairing(adb: adb).around(locked: args.last != "copies") { try await ShareCheck(adb: adb, server: makeServer())(onlyCopies: args.last == "copies") }

case "notice-check":
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await NoticeCheck(adb: adb, server: makeServer(), isIdle: args.last == "idle", isTimer: args.last == "timer")() }

case "seek-check":
    let adb = makeAdb()
    await KeptPairing(adb: adb).around(locked: nil) { try await SeekCheck(adb: adb, server: makeServer())() }

case "call-check":
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await CallCheck(adb: adb, server: makeServer())() }

case "link-check":
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await LinkCheck(adb: adb, server: makeServer())() }

case "hour-check":
    // The log of an hour has to show each line at once.
    setvbuf(stdout, nil, _IOLBF, 0)
    let numbers = args.dropFirst(2).map { UInt64($0) ?? 0 }
    let minutes = Int(numbers.first ?? 60)
    guard let kind = args.dropFirst().first, ["networks", "apps"].contains(kind), (1...600).contains(minutes) else { fail(usage) }
    let adb = makeAdb()
    await KeptPairing(adb: adb).around {
        if kind == "apps" { return try await HourAppsCheck(adb: adb, server: makeServer(), minutes: minutes)() }
        try await HourCheck(adb: adb, server: makeServer(), minutes: minutes, seed: numbers.dropFirst().first ?? UInt64.random(in: 1...999_999))()
    }

case "home-check":
    let folder = args.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await HomeCheck(adb: adb, server: makeServer(), folder: folder)() }

case "turn-check":
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await TurnCheck(adb: adb, server: makeServer())() }

case "launch-check":
    let folder = args.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await LaunchCheck(adb: adb, server: makeServer(), folder: folder)() }

case "resize-check":
    let folder = args.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await ResizeCheck(adb: adb, server: makeServer(), folder: folder)() }

case "screen-check":
    let folder = args.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await ScreenCheck(adb: adb, server: makeServer(), folder: folder)() }

case "quick-check":
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await ScreenCheck(adb: adb, server: makeServer(), folder: nil, isQuick: true)() }

case "frames-check":
    let numbers = args.dropFirst().filter { $0 != "wifi" }.map { Int($0) ?? 0 }
    let (rate, seconds) = (numbers.first ?? 60, numbers.dropFirst().first ?? 20)
    guard numbers.count <= 2, (1...240).contains(rate), (5...300).contains(seconds) else { fail(usage) }
    let adb = makeAdb()
    await KeptPairing(adb: adb).around {
        try await FramesCheck(adb: adb, server: makeServer(), wifi: args.contains("wifi"), rate: UInt8(rate), seconds: seconds)()
    }

case "fling-check":
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await FlingCheck(adb: adb, server: makeServer(), wifi: args.contains("wifi"))() }

case "scroll-check":
    do {
        let words = args.dropFirst(), rate = words.lazy.compactMap { UInt8($0) }.first, known = ["wifi", "mac", "lumped"]
        let gesture = try words.first { !known.contains($0) && UInt8($0) == nil }.map { try ScrollGesture(text: String(contentsOfFile: $0, encoding: .utf8)) }
        let check = ScrollCheck(way: words.contains("mac") ? .mac : words.contains("wifi") ? .wifi : .usb, isLumped: words.contains("lumped"), rate: rate ?? 60, gesture: gesture ?? .usual,
                                file: ProcessInfo.processInfo.environment["MIRROR_SCROLL_FILE"].map { URL(fileURLWithPath: $0) })
        if check.way == .mac { try await check() } else {
            let adb = makeAdb()
            await KeptPairing(adb: adb).around { try await check(adb: adb, server: makeServer()) }
        }
    } catch { fail("\(describe(error))") }

case "scroll-record":
    let seconds = args.dropFirst(2).first.map { Int($0) ?? 0 } ?? 60
    guard let path = args.dropFirst().first, (5...300).contains(seconds) else { fail(usage) }
    do { try await ScrollRecord(file: URL(fileURLWithPath: path), seconds: seconds)() } catch { fail("\(error)") }

case "type-check":
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await TypeCheck(adb: adb, server: makeServer(), route: args.contains("moves") ? .moves : args.contains("wifi") ? .wifi : .usb)() }

case "back-check":
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await BackCheck(adb: adb, server: makeServer())() }

case "switcher-check":
    let folder = args.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
    let adb = makeAdb()
    await KeptPairing(adb: adb).around { try await SwitcherCheck(adb: adb, server: makeServer(), folder: folder)() }

case "latency-check" where args.dropFirst().first == "link":
    let adb = makeAdb()
    await KeptPairing(adb: adb).around {
        try await LatencyCheck.overLink(adb: adb, server: makeServer(), wifi: args.dropFirst(2).first == "wifi")
    }

case "latency-check":
    let adb = makeAdb()
    let server = makeServer()
    do {
        let phone: PhoneEndpoint
        if let forced = ProcessInfo.processInfo.environment["MIRROR_SERIAL"] {
            guard let device = try await adb.devices().first(where: { $0.serial == forced && $0.isReady }) else {
                fail("MIRROR_SERIAL is not a connected phone")
            }
            phone = PhoneEndpoint(serial: device.serial, transport: device.transport, model: device.model ?? "phone")
        } else {
            phone = try await PhoneLocator(adb: adb).locate()
        }
        try await LatencyCheck(session: ScrcpyWindowSession(adbPath: adb.adbPath), adb: adb, serverPath: server.path,
                               phone: phone, route: "\(phone.transport)")()
    } catch { fail("\(error)") }

case "snapshot":
    let given = Array(args.dropFirst())
    guard given.count >= 2 else { fail(usage) }
    let size = given.count > 2 ? given[2].split(whereSeparator: { "x/".contains($0) }).compactMap { Int($0) } : [1080, 2340, 420]
    guard size.count == 3, size.allSatisfy({ (100...4096).contains($0) }) else { fail("size is \(given[2]), expected WIDTHxHEIGHT/DPI") }
    let adb = makeAdb()
    do {
        try await Snapshot(adb: adb, server: makeServer(), phone: PhoneLocator(adb: adb).locate(), component: given[0],
                           file: URL(fileURLWithPath: given[1]), size: (size[0], size[1], size[2]), systemBars: given.count > 3 && given[3] == "bars")()
    } catch { fail("\(error)") }

case "locate":
    do {
        let phone = try await PhoneLocator(adb: makeAdb()).locate()
        print("PASS: \(phone.model) via \(phone.transport) as \(phone.serial)")
        if let address = UserDefaultsPhoneStore().loadAddress() { print("saved Wi-Fi address: \(address)") }
    } catch {
        fail("\(error)")
    }

case "clipboard-roundtrip":
    let adb = makeAdb()
    let server = makeServer()
    let phone: PhoneEndpoint
    do { phone = try await PhoneLocator(adb: adb).locate() } catch { fail("\(error)") }

    // Two sessions: A stands in for the Mac bridge, B makes a change "on the phone".
    let a = ScrcpyControlSession(adb: adb, serial: phone.serial, server: server)
    let b = ScrcpyControlSession(adb: adb, serial: phone.serial, server: server)
    do {
        try await a.start()
        try await b.start()
    } catch {
        fail("\(error)")
    }
    defer { a.stop(); b.stop() }

    let toA = "mirror-check-\(UInt32.random(in: 0..<UInt32.max))"
    let waitA = ClipboardWaiter(session: a, want: toA)
    b.send(ScrcpyControlWire.setClipboard(toA))
    guard waitA.wait(seconds: 4) else { fail("phone-to-Mac: session A never saw \(toA)") }
    print("phone-to-Mac ok")

    let toB = "mirror-check-\(UInt32.random(in: 0..<UInt32.max))"
    let waitB = ClipboardWaiter(session: b, want: toB)
    a.send(ScrcpyControlWire.setClipboard(toB))
    guard waitB.wait(seconds: 4) else { fail("Mac-to-phone: session B never saw \(toB)") }
    print("Mac-to-phone ok")
    await a.finishCleanUp()
    await b.finishCleanUp()
    print("PASS: clipboard round trip on \(phone.serial)")

case "companion":
    let adb = makeAdb()
    guard let usb = (try? await adb.devices())?.first(where: { $0.transport == .usb && $0.isReady }) else {
        fail("plug the phone in over USB: pm grant needs the cable or an adb connection")
    }
    let setup = CompanionSetup(adb: adb)
    if CommandLine.arguments.count > 2 {
        do { try await setup.install(serial: usb.serial, apk: CommandLine.arguments[2]) } catch { fail("\(error)") }
        print("installed \(CommandLine.arguments[2])")
    }
    let outcome = await setup.run(serial: usb.serial)
    guard case .approved = outcome else { fail("\(outcome)") }
    print("PASS: \(outcome)")

default:
    print(usage)
    exit(2)
}
