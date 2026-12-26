import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// A window's session on the fake phone, with real pictures through the whole path.
@Suite("Window session over the link", .enabled(if: SyntheticVideo.isAvailable), .timeLimit(.minutes(1)))
struct LinkWindowSessionTests {
    private let clock = LinkTestClock()
    private let phone: LinkFakePhone
    private let wifi = LinkTestFinder(.lastAddress)
    private let usb = LinkTestFinder(.usb)
    private let link: PhoneLink
    private let session: LinkWindowSession
    private let first: SyntheticVideo
    private let second: SyntheticVideo
    private let set: PlayerSetUp
    private let events = LinkBox<[WindowSessionEvent]>([])

    init() async throws {
        let mac = try MacIdentity()
        phone = try LinkFakePhone(mac: mac)
        first = try SyntheticVideo(codec: .h265, width: 640, height: 480, count: 12, firstPTS: 1_000_000)
        second = try SyntheticVideo(codec: .h265, width: 640, height: 480, count: 12, firstPTS: 5_000_000)
        let store = MemoryPairingStore(identity: mac, phone: PairedPhone(
            serial: "SER1", model: "", certificate: phone.identity.certificate, port: 1))
        link = PhoneLink(store: store, finders: [wifi, usb], triggers: [], build: "test", clock: clock)
        let set = PlayerSetUp([first, second])
        self.set = set
        session = LinkWindowSession(link: link) { onPicture, onEvent in
            LinkMediaPlayer(
                playback: set.playback, keyFrameInterval: .seconds(60),
                onPicture: { picture, pts in
                    set.recorder.add(.picture(picture, pts))
                    onPicture(picture)
                }, onEvent: onEvent)
        }
        session.onEvent = { [events] event in events.edit { $0.append(event) } }
        wifi.paths.value = [try await phone.addPath()]
    }

    /// New video connections start with this clip.
    private func use(_ clip: SyntheticVideo) async {
        await phone.change {
            $0.video = clip.linkConfig
            $0.keyFrame = clip.linkFrames()[0]
            $0.sound = AudioConfig(codec: .pcm, sampleRate: 48_000, channels: 2, setup: Data())
        }
    }

    private func start(app: String? = nil) async throws {
        await use(first)
        try await link.start()
        let config = NativeMirrorConfig(mode: .desk(width: 640, height: 480, dpi: 240), serverPath: "")
        try await session.start(config, on: PhoneEndpoint(serial: "SER1", transport: .usb, model: "Fake"), app: app)
    }

    private func times(_ clip: SyntheticVideo, _ count: Int) -> [Int64] { clip.frames.prefix(count).map { Int64($0.pts) } }

    private func has(_ expected: [WindowSessionEvent]) async -> Bool {
        let done = await linkEventually { events.value == expected }
        if !done { Issue.record("events: \(events.value), expected: \(expected)") }
        return done
    }

    @Test("Opens the app on a display of the window's size, shows it, and sends input in order")
    func opens() async throws {
        try await start(app: "com.example.app")
        for frame in first.linkFrames().dropFirst() { await phone.sendVideo(frame) }
        #expect(await set.shown(12) == times(first, 12))
        #expect(await has([.size(CGSize(width: 640, height: 480)), .live, .display(7)]))
        let request = await phone.received.compactMap { if case .openSession(let request) = $0 { request } else { nil } }.first
        #expect(request?.width == 640 && request?.height == 480 && request?.dpi == 240 && request?.maxFps == 60)
        #expect(request?.startApp == "com.example.app" && request?.audioCodec == .pcm && request?.systemBars == true)

        for number in 0..<200 { session.sendControl(Data([2, UInt8(number)])) }
        #expect(await linkEventually { await phone.count(.scrcpyControl) == 200 })
        let sent = await phone.received.compactMap { if case .scrcpyControl(let control) = $0 { control.message.last } else { nil } }
        #expect(sent == (0..<200).map { UInt8($0) })

        session.stop()
        #expect(await linkEventually { await phone.held.isEmpty })
    }

    @Test("The connection breaks: the last picture stays, and the next one is whole", arguments: [true, false])
    func resumes(startsWithKeyFrame: Bool) async throws {
        try await start()
        for frame in first.linkFrames()[1..<6] { await phone.sendVideo(frame) }
        #expect(await set.shown(6) == times(first, 6))
        await phone.sendSound(Data(repeating: 7, count: 3840))
        #expect(await linkEventually { set.playback.settle(); return set.output.calls == ["start"] })

        await use(second)
        await phone.change { $0.sendsKeyFrames = startsWithKeyFrame }
        await phone.cut()
        if !startsWithKeyFrame {
            #expect(await linkEventually { await phone.isSwitching })
            // Builds on a key frame that never came.
            await phone.sendVideo(second.linkFrames()[1])
            #expect(await set.shown(6) == times(first, 6))
            #expect(events.value.contains(.reconnecting) && events.value.last != .live)
            await phone.sendVideo(second.linkFrames()[0])
        }
        #expect(await has([.size(CGSize(width: 640, height: 480)), .live, .display(7), .reconnecting, .display(7), .live]))
        for frame in second.linkFrames().dropFirst() { await phone.sendVideo(frame) }
        #expect(await set.shown(18) == times(first, 6) + times(second, 12))
        set.playback.settle()
        #expect(set.output.calls == ["start", "stop"])
        #expect(await phone.count(.requestKeyFrame) == 0)
    }

    @Test("A bad frame sends one request for a key frame, however many frames follow it")
    func badFrame() async throws {
        try await start()
        var frames = first.linkFrames()
        frames[1].data = Data([1, 2, 3])
        for frame in frames.dropFirst() { await phone.sendVideo(frame) }
        #expect(await linkEventually { await phone.count(.requestKeyFrame) == 1 })
        for frame in second.linkFrames() { await phone.sendVideo(frame) }
        #expect(await linkEventually { set.recorder.shown.count >= 12 })
        #expect(await set.shown(13).suffix(12) == times(second, 12)[...])
        #expect(await phone.count(.requestKeyFrame) == 1)
    }

    @Test("A bad first frame is asked for again once the session is known")
    func badStart() async throws {
        await phone.change { $0.keyFrame.timeUs = 1 }
        await use(first)
        await phone.change { $0.keyFrame.data = Data([1, 2, 3]) }
        try await link.start()
        let config = NativeMirrorConfig(mode: .defaultDesk, serverPath: "", soloApp: true)
        try await session.start(config, on: PhoneEndpoint(serial: "", transport: .usb, model: ""), app: nil)
        #expect(await linkEventually { await phone.count(.requestKeyFrame) == 1 })
    }

    @Test("Mirror Home opens in order with the input. A phone without it says so, and the session goes on", arguments: [0, 1])
    func home(minor: UInt8) async throws {
        await phone.change {
            $0.minor = minor
            $0.home = HomeResult(outcome: .notInstalled, detail: "")
        }
        try await start()
        session.sendControl(Data([1]))
        session.openHome()
        session.sendControl(Data([2]))
        #expect(await linkEventually { events.value.contains { if case .noHome = $0 { true } else { false } } })
        #expect(await linkEventually { await phone.count(.scrcpyControl) == 2 })
        let order = await phone.received.map(\.payload.messageType).filter { [.scrcpyControl, .openHome].contains($0) }
        #expect(order == (minor == 0 ? [.scrcpyControl, .scrcpyControl] : [.scrcpyControl, .openHome, .scrcpyControl]))
    }

    @Test("A new size goes out in order with the input. An older helper gets scrcpy's message", arguments: [2, 3])
    func resize(minor: UInt8) async throws {
        await phone.change { $0.minor = minor }
        try await start()
        let size = ResizeDisplay(width: 674, height: 1462, dpi: 262)
        session.sendControl(Data([1]))
        session.resize(size)
        session.sendControl(Data([2]))
        #expect(await linkEventually { await phone.input.last == Data([2]) })
        let old = ScrcpyControlEncoder.resizeDisplay(width: 674, height: 1462)
        #expect(await phone.input == (minor == 2 ? [Data([1]), old, Data([2])] : [Data([1]), Data([2])]))
        let sent = await phone.received.filter { [.scrcpyControl, .resizeDisplay].contains($0.payload.messageType) }
        #expect(sent.count == 3 && (minor == 2 || sent[1] == .resizeDisplay(size)))
    }

    @Test("A scroll goes out in order with the input. An older helper gets plain touches", arguments: [8, 9, 10])
    func trackpad(minor: UInt8) async throws {
        await phone.change { $0.minor = minor }
        try await start()
        let step = TouchpadScroll(action: .begin, x: 1, y: 2, width: 10, height: 20, dx: 0, dy: 0, timeMs: 7)
        session.sendControl(Data([1]))
        let pair = TouchPair(action: .begin, x0: 1, y0: 2, x1: 3, y1: 4, width: 10, height: 20, timeMs: 7)
        session.trackpad(.scroll(step), old: [Data([5]), Data([6])])
        session.trackpad(.pair(pair), old: [Data([7])])
        session.sendControl(Data([2]))
        #expect(await linkEventually { await phone.input.last == Data([2]) })
        let expected: [UInt8] = minor == 8 ? [1, 5, 6, 7, 2] : minor == 9 ? [1, 7, 2] : [1, 2]
        #expect(await phone.input == expected.map { Data([$0]) })
        let sent = await phone.received.filter { [.scrcpyControl, .touchpadScroll, .touchPair].contains($0.payload.messageType) }
        #expect(minor == 8 || sent[1] == .touchpadScroll(step))
        #expect(minor < 10 || sent.count == 4 && sent[2] == .touchPair(pair))
    }

    @Test("Typing goes out in order with the input. An older helper gets none", arguments: [10, 11])
    func typing(minor: UInt8) async throws {
        await phone.change { $0.minor = minor }
        try await start()
        let edit = EditText(sequence: 1, action: .insert, before: 0, length: 0, text: "é", caret: 1)
        let press = PressKey(sequence: 2, key: 67, modifiers: 0)
        session.type(.edit(edit))
        session.type(.press(press))
        session.sendControl(Data([2]))
        #expect(await linkEventually { await phone.input.last == Data([2]) })
        let sent = await phone.received.filter { [.scrcpyControl, .editText, .pressKey].contains($0.payload.messageType) }
        #expect(minor == 10 ? sent.count == 1 : sent.prefix(2) == [.editText(edit), .pressKey(press)])
    }

    @Test("The window hears of the hardware keyboard, and its keys go out in order with the input")
    func hardKeys() async throws {
        await phone.change { $0.minor = 12 }
        try await start()
        let keys = HardKeys(modifiers: 1, capsLock: false, keys: Data([4]))
        session.type(.keys(keys))
        session.sendControl(Data([2]))
        #expect(await linkEventually { await phone.input.last == Data([2]) })
        let sent = await phone.received.filter { $0.payload.messageType == .hardKeys }
        #expect(sent == [.hardKeys(keys)])
        #expect(LinkSession.ScreenNews(.hardKeyboard(HardKeyboard(ready: true))) == .hardKeyboard(HardKeyboard(ready: true)))
    }

    @Test("Questions about the apps go out in order with the input, and the answers come back")
    func tasks() async throws {
        let app = TaskInfo(request: 1, task: 11, app: "com.example.app", label: "App", visible: true, hasPicture: true)
        await phone.change { $0.tasks = [app] }
        try await start()
        session.sendControl(Data([1]))
        session.ask(.list(ListTasks(request: 1)))
        session.sendControl(Data([2]))
        session.ask(.picture(GetTaskPicture(request: 2, task: 11)))
        session.ask(.command(TaskCommand(request: 3, task: 99, action: .end)))
        let answers: [LinkSession.TaskAnswer] = [
            .info(app), .list(TaskList(request: 1, outcome: .done, count: 1, detail: "")),
            .picture(TaskPicture(request: 2, task: 11, width: 0, height: 0, jpeg: Data(), icon: Data())),
            .result(TaskResult(request: 3, task: 99, outcome: .notOnDisplay, detail: "")),
        ]
        #expect(await linkEventually { events.value.compactMap { if case .task(let answer) = $0 { answer } else { nil } } == answers })
        let order = await phone.received.map(\.payload.messageType).filter { [.scrcpyControl, .listTasks].contains($0) }
        #expect(order == [.scrcpyControl, .listTasks, .scrcpyControl])
    }

    @Test("A helper of version 1.1 gets no question it would not answer")
    func tasksOnOldHelper() async throws {
        await phone.change { $0.minor = 1 }
        try await start()
        session.ask(.list(ListTasks(request: 1)))
        #expect(await linkEventually { events.value.contains(.noTasks) })
        session.sendControl(Data([1]))
        #expect(await linkEventually { await phone.count(.scrcpyControl) == 1 })
        #expect(await phone.count(.listTasks) == 0)
    }

    @Test("News about the screen arrives, and requests go out in order with the input")
    func screen() async throws {
        try await start()
        session.sendControl(Data([1]))
        session.ask(.reserveBars(ReserveBars(top: 118, bottom: 63)))
        session.ask(.checkHidden)
        session.ask(.goBack)
        session.ask(.openOnPhone(OpenOnPhone(task: 11)))
        session.sendControl(Data([2]))
        #expect(await linkEventually { await phone.count(.scrcpyControl) == 2 })
        let screen: [LinkMessageType] = [.reserveBars, .checkHidden, .goBack, .openOnPhone]
        let order = await phone.received.map(\.payload.messageType).filter { screen.contains($0) || $0 == .scrcpyControl }
        #expect(order == [.scrcpyControl] + screen + [.scrcpyControl])

        let front = FrontApp(task: 11, app: "com.example.app", label: "App", hidesTopBar: false, hidesBottomBar: true)
        let status = PhoneStatus(battery: 80, charging: true, wifi: 4, mobile: 255, clock24: true, timeZone: "Europe/Berlin")
        await phone.sendControl(front)
        await phone.sendControl(status)
        await phone.sendControl(BarsReserved(outcome: .done, detail: ""))
        await phone.sendControl(HiddenResult(task: 11, hidden: true))
        await phone.sendControl(BackResult(outcome: .done, detail: ""))
        await phone.sendControl(OpenedOnPhone(outcome: .done, detail: ""))
        let news: [LinkSession.ScreenNews] = [
            .front(front), .status(status), .bars(BarsReserved(outcome: .done, detail: "")), .hidden(HiddenResult(task: 11, hidden: true)),
            .back(BackResult(outcome: .done, detail: "")), .openedOnPhone(OpenedOnPhone(outcome: .done, detail: "")),
        ]
        #expect(await linkEventually { events.value.compactMap { if case .screen(let each) = $0 { each } else { nil } } == news })
    }

    @Test("A helper of version 1.3 is not asked for space, and the window hears that")
    func screenOnOldHelper() async throws {
        await phone.change { $0.minor = 3 }
        try await start()
        session.ask(.reserveBars(ReserveBars(top: 118, bottom: 63)))
        #expect(await linkEventually { events.value.contains(.noBars) })
        #expect(await phone.count(.reserveBars) == 0)
    }

    @Test("App catalog requests go out in order and return entries, icons, and launch results")
    func apps() async throws {
        let entry = AppEntry(request: 1, component: "com.example.app/.Main", profile: 0, label: "App", iconHash: 42, paused: false, work: false)
        await phone.change { $0.apps = [entry] }
        try await start()
        session.ask(.list(ListApps(request: 1)))
        session.ask(.icon(GetAppIcon(request: 2, component: "com.example.app/.Main", profile: 0)))
        session.ask(.launch(LaunchApp(request: 3, component: "com.example.app/.Main", profile: 0)))
        let expected: [LinkSession.AppAnswer] = [
            .entry(entry),
            .list(AppList(request: 1, outcome: .done, count: 1, detail: "", iconCorner: 500)),
            .icon(AppIcon(request: 2, component: "com.example.app/.Main", profile: 0, png: Data([1, 2, 3]), startColor: 0xFF336699)),
            .launched(LaunchResult(request: 3, outcome: .done, detail: "")),
        ]
        #expect(await linkEventually { events.value.compactMap { if case .app(let answer) = $0 { answer } else { nil } } == expected })
    }

    @Test("A helper of version 1.4 reports noApps instead of sending link 1.5 app requests")
    func appsOnOldHelper() async throws {
        await phone.change { $0.minor = 4 }
        try await start()
        session.ask(.list(ListApps(request: 1)))
        #expect(await linkEventually { events.value.contains(.noApps) })
        #expect(await phone.count(.listApps) == 0)
    }

    @Test("A move between USB and Wi-Fi keeps the display and shows no gap in the events")
    func moves() async throws {
        try await start()
        usb.paths.value = [try await phone.addPath(.usb)]
        try await link.moveSessions(to: .usb)
        #expect(await session.session?.path?.kind == .usb)
        try await link.moveSessions(to: .lastAddress)
        #expect(await session.session?.path?.kind == .lastAddress)
        #expect(await has([.size(CGSize(width: 640, height: 480)), .live, .display(7), .display(7), .display(7)]))
        #expect(await phone.held.count == 1)
    }

    @Test("Connections dropped on purpose come back in the same session")
    func dropped() async throws {
        try await start()
        await session.session?.dropConnections()
        #expect(await has([.size(CGSize(width: 640, height: 480)), .live, .display(7), .reconnecting, .display(7), .live]))
        #expect(await phone.held.count == 1)
    }

    @Test("Stopping while it opens leaves no display on the phone")
    func stopEarly() async throws {
        await phone.change { $0.sendsKeyFrames = false }
        let opening = Task { try await start() }
        #expect(await linkEventually { await phone.held.count == 1 })
        session.stop()
        await #expect(throws: (any Error).self) { try await opening.value }
        #expect(await linkEventually { await phone.held.isEmpty })
        #expect(!events.value.contains(.live))
    }

    @Test("Stopping before the session is asked for opens none")
    func stopAtOnce() async throws {
        await use(first)
        try await link.start()
        let window = LinkBox<LinkWindowSession?>(nil)
        let session = LinkWindowSession(link: link) { [set] onPicture, onEvent in
            window.value?.stop()
            return LinkMediaPlayer(playback: set.playback, onPicture: { picture, _ in onPicture(picture) }, onEvent: onEvent)
        }
        window.value = session
        defer { window.value = nil }
        let config = NativeMirrorConfig(mode: .desk(width: 640, height: 480, dpi: 240), serverPath: "")
        await #expect(throws: CancellationError.self) {
            try await session.start(config, on: PhoneEndpoint(serial: "", transport: .usb, model: ""), app: nil)
        }
        #expect(session.session == nil)
        #expect(await phone.count(.openSession) == 0)
    }

    @Test("The phone's own screen is refused with a reason")
    func panelOff() async throws {
        let config = NativeMirrorConfig(mode: .panelOff, serverPath: "")
        await #expect(throws: LinkWindowError.self) {
            try await session.start(config, on: PhoneEndpoint(serial: "", transport: .usb, model: ""), app: nil)
        }
    }
}
