import Foundation
import MirrorDesk
import MirrorRenderer
import CoreVideo

// Scripted checks against a real phone. Each command prints PASS or FAIL and exits 0 or 1.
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
//                                             (every link check replaces the phone's pairing)
//   swift run mirror-desk home-check [folder] Mirror Home over the new link: open, find and touch
//                                             an app, Home, Back. Saves pictures in the folder.
//   swift run mirror-desk switcher-check [folder]  the App Switcher over the new link, with Calculator
//                                             and Clock: list, pictures, switch, end, close the window
//   swift run mirror-desk snapshot <component> <png> [WxH/DPI [bars]]  picture of one activity on a virtual display
//   swift run mirror-desk push <file>         resumable push to Download/ with progress
//   swift run mirror-desk companion [apk]     install (with an apk) and set up the phone app
//                                             that turns Wireless debugging on after a reboot

let usage = "usage: mirror-desk locate | clipboard-roundtrip | stream-check [desk [package]] | session-check | latency-check [link [wifi]] | link-check | home-check [folder] | switcher-check [folder] | snapshot <component> <png> [WxH/DPI [bars]] | push <file> | companion [apk]"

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

/// Waits for `want` to arrive as a CLIPBOARD message on `session`.
final class ClipboardWaiter: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    private let want: String
    init(session: ScrcpyControlSession, want: String) {
        self.want = want
        session.onMessage = { [self] message in
            if case .clipboard(let text) = message, text == self.want { semaphore.signal() }
        }
    }
    func wait(seconds: Double) -> Bool { semaphore.wait(timeout: .now() + seconds) == .success }
}

final class LogBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var value = ""
    func append(_ s: String) { lock.withLock { value += s } }
    var text: String { lock.withLock { value } }
}

/// Counts decoded frames from a native session.
final class FrameCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var size = CGSize.zero
    func add(_ s: CGSize) { lock.withLock { count += 1; size = s } }
    var snapshot: (Int, CGSize) { lock.withLock { (count, size) } }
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
    let phone: PhoneEndpoint
    do { phone = try await PhoneLocator(adb: adb).locate() } catch { fail("\(error)") }
    let mode: MirrorMode = args.dropFirst().first == "desk" ? .defaultDesk : .panelOff
    let config = NativeMirrorConfig(mode: mode, serverPath: server.path)
    let client = ScrcpyStreamClient()
    let counter = FrameCounter()
    client.onPixelBuffer = { buffer, _ in
        counter.add(CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer)))
    }
    client.onStateChanged = { print("state: \($0)") }
    let displayLog = LogBuffer()
    client.onServerLog = { displayLog.append($0) }
    do {
        try await client.start(serial: phone.serial, adbPath: adb.adbPath, maxSize: config.maxSize,
                               maxFps: NativeMirrorConfig.maxFps, options: config.streamOptions)
    } catch { fail("\(error)") }
    try? await Task.sleep(nanoseconds: 3_000_000_000)
    if let package = args.dropFirst(2).first {
        guard let id = PhoneApps.virtualDisplayID(inServerLog: displayLog.text) else { fail("no virtual display id in server log") }
        client.sendControl(ScrcpyControlEncoder.startApp(packageName: package))
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        let out = try? await ProcessCommandRunner().run(adb.adbPath, ["-s", phone.serial, "shell", "dumpsys", "activity", "activities"])
        // Tasks are listed per display; find this display's block and check the app is in it.
        let dump = out?.stdout ?? ""
        let block = dump.components(separatedBy: "Display #").first { $0.hasPrefix("\(id) ") } ?? ""
        if !block.contains(package) { fail("\(package) not on display \(id)") }
        print("PASS: \(package) opened on virtual display \(id)")
    }
    try? await Task.sleep(nanoseconds: 2_000_000_000)
    client.stop()
    let (frames, size) = counter.snapshot
    // A still screen sends few frames; any decoded frame proves the path works.
    if frames == 0 { fail("no frames decoded") }
    print("PASS: \(frames) frames at \(Int(size.width))x\(Int(size.height)) via \(phone.transport)")

case "session-check":
    let adb = makeAdb()
    let server = makeServer()
    do {
        try await SessionCheck(adb: adb, server: server, phone: PhoneLocator(adb: adb).locate())()
    } catch { fail("\(error)") }

case "link-check":
    do { try await LinkCheck(adb: makeAdb(), server: makeServer())() } catch { fail(describe(error)) }

case "home-check":
    let folder = args.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
    do { try await HomeCheck(adb: makeAdb(), server: makeServer(), folder: folder)() } catch { fail(describe(error)) }

case "switcher-check":
    let folder = args.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
    do { try await SwitcherCheck(adb: makeAdb(), server: makeServer(), folder: folder)() } catch { fail(describe(error)) }

case "latency-check" where args.dropFirst().first == "link":
    let adb = makeAdb()
    let server = makeServer()
    do {
        let temporary = try await TemporaryLink.open(adb: adb, server: server)
        let wifi = args.dropFirst(2).first == "wifi"
        do {
            let check = LatencyCheck(session: LinkWindowSession(link: temporary.link), adb: adb, serverPath: server.path,
                                     phone: temporary.phone, route: "the link on \(wifi ? "Wi-Fi" : "USB")")
            try await check { if wifi { try await temporary.link.moveSessions(to: .lastAddress) } }
        } catch {
            try? await temporary.remove()
            throw error
        }
        try await temporary.remove()
    } catch { fail(describe(error)) }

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
