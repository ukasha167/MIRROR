import Foundation
import Testing
@testable import MirrorLink

/// Remembers what the session delivers, as short text.
final class LinkTestSink: LinkMediaSink {
    let log = LinkBox<[String]>([])
    /// The queue that delivered the last picture.
    let queue = LinkBox("")

    func videoConfig(_ config: VideoConfig) { add("config") }
    func videoFrame(_ frame: VideoFrame) {
        queue.edit { $0 = String(cString: __dispatch_queue_get_label(nil)) }
        add(frame.keyFrame ? "key \(frame.timeUs)" : "\(frame.timeUs)")
    }
    func audioConfig(_ config: AudioConfig) { add("sound config") }
    func audioPacket(_ packet: AudioPacket) { add("sound \(packet.timeUs)") }

    private func add(_ entry: String) { log.edit { $0.append(entry) } }

    func has(_ entry: String) async -> Bool { await linkEventually { self.log.value.contains(entry) } }
    var pictures: [String] { log.value.filter { !$0.hasPrefix("sound") } }
}

extension OpenSession {
    static func test(audio: AudioCodec = .none) -> OpenSession {
        OpenSession(
            session: LinkSession.newID(), width: 1080, height: 2340, dpi: 420, maxFps: 60, systemBars: true,
            videoCodec: .h265, bitRate: 8_000_000, audioCodec: audio, startApp: ""
        )
    }
}

@Suite("Link session on a fake phone", .timeLimit(.minutes(1)))
struct LinkSessionTests {
    private let clock = LinkTestClock()
    private let sink = LinkTestSink()
    private let phone: LinkFakePhone
    private let session: LinkSession
    private let signals = LinkBox<[LinkSession.Signal]>([])

    init() throws {
        phone = try LinkFakePhone(mac: MacIdentity())
        session = LinkSession(.test(audio: .opus), credentials: try phone.credentials(), sink: sink, clock: clock)
        let (stream, signals) = (session.signals, signals)
        Task { for await signal in stream { signals.edit { $0.append(signal) } } }
    }

    private func pings() async -> Int {
        await phone.received.count { if case .ping = $0 { true } else { false } }
    }

    private func signalled(_ signal: LinkSession.Signal, times: Int = 1) async -> Bool {
        await linkEventually { signals.value.count { $0 == signal } >= times }
    }

    @Test("Opens with a configuration and a key frame, then delivers picture and sound in order")
    func opens() async throws {
        try await session.move(to: phone.addPath())
        #expect(session.id.uuidString.hasPrefix("4D52"))
        for _ in 0..<50 { await phone.sendFrame() }
        await phone.sendSound()
        #expect(await sink.has("51"))
        #expect(sink.pictures == ["config", "key 1"] + (2...51).map(String.init))
        #expect(await sink.has("sound 52"))
        #expect(await phone.openConnections == 3)
    }

    @Test("A picture is decoded on the queue where it arrived, without waking another thread")
    func sameThread() async throws {
        try await session.move(to: phone.addPath())
        await phone.sendFrame()
        #expect(await sink.has("2"))
        #expect(sink.queue.value == "dev.mirror.link")
    }

    @Test("Mirror Home: the phone's answer arrives as an event, and an older helper gets no message")
    func home() async throws {
        let answer = HomeResult(outcome: .notInstalled, detail: "none")
        await phone.change { $0.home = answer }
        try await session.move(to: phone.addPath())
        try await session.openHome()
        for await event in session.events { if event == .home(answer) { break } }
        #expect(await phone.count(.openHome) == 1)

        await phone.change { $0.minor = 0 }
        try await session.move(to: phone.addPath(.usb))
        await #expect(throws: LinkFailure.notSupported(.openHome, phone: "1.0")) { try await session.openHome() }
        try await session.sendControl(Data([0]))
        #expect(await linkEventually { await phone.count(.scrcpyControl) == 1 })
        #expect(await phone.count(.openHome) == 1)
    }

    @Test("An empty display sends no picture: the session opens, and the first picture shows when it comes")
    func opensWithoutPicture() async throws {
        await phone.change { $0.sendsKeyFrames = false }
        let path = try await phone.addPath()
        let opening = Task { try await session.move(to: path) }
        let limit = clock.now + LinkSession.emptyDisplayWait
        #expect(await linkEventually { clock.waits.contains(limit) })
        clock.advance(LinkSession.emptyDisplayWait)
        try await opening.value
        try await session.sendControl(Data([0]))
        #expect(await linkEventually { await phone.count(.scrcpyControl) == 1 })
        #expect(sink.pictures.isEmpty)
        await phone.sendFrame(key: true)
        #expect(await linkEventually { sink.pictures.last?.hasPrefix("key") == true })
        #expect(sink.pictures.first == "config")
    }

    @Test("Pings every 500 ms and measures the round trip")
    func pinging() async throws {
        try await session.move(to: phone.addPath())
        #expect(await linkEventually { await pings() == 1 })
        #expect(await linkEventually { await session.roundTrip == .zero })
        for count in 2...4 {
            clock.advance(Heartbeat.interval)
            #expect(await linkEventually { await pings() == count })
        }
    }

    @Test("Weak after 700 ms of silence, lost after 2 s, good again when the phone speaks")
    func silence() async throws {
        let path = try await phone.addPath()
        try await session.move(to: path)
        #expect(await linkEventually { await session.roundTrip != nil })
        await phone.silence(path)
        clock.advance(.milliseconds(500)) // the ping without an answer
        #expect(await linkEventually { await pings() == 2 })
        clock.advance(.milliseconds(500))
        #expect(await linkEventually { await pings() == 3 })
        #expect(await signalled(.health(.good)))
        #expect(signals.value == [.health(.good)])
        clock.advance(.milliseconds(200))
        #expect(await signalled(.health(.late)))
        clock.advance(.milliseconds(800))
        #expect(await signalled(.health(.lost)))
        await phone.unsilence(path)
        await phone.sendFrame()
        #expect(await signalled(.health(.good), times: 2))
        #expect(signals.value == [.health(.good), .health(.late), .health(.lost), .health(.good)])
    }

    @Test("Moves to another path: old frames until the new key frame, then the old path closes")
    func moves() async throws {
        try await session.move(to: phone.addPath())
        await phone.sendFrame()
        await phone.change { $0.sendsKeyFrames = false }
        let usb = try await phone.addPath(.usb)
        let move = Task { try await session.move(to: usb) }
        #expect(await linkEventually { await phone.isSwitching })
        await phone.sendFrame()
        await phone.sendFrame()
        #expect(await sink.has("4"))
        #expect(await session.path?.kind == .lastAddress)
        await phone.sendFrame(key: true)
        await phone.sendFrame()
        try await move.value
        #expect(await sink.has("6"))
        #expect(sink.pictures == ["config", "key 1", "2", "3", "4", "config", "key 5", "6"])
        #expect(await session.path == usb)
        #expect(await linkEventually { await phone.openConnections == 3 })
        #expect(await signalled(.health(.good), times: 2))
        #expect(!signals.value.contains(.health(.late)) && !signals.value.contains(.health(.lost)))
    }

    @Test("Resumes after the connections were cut", arguments: [true, false])
    func resumes(phoneHeldIt: Bool) async throws {
        let path = try await phone.addPath()
        try await session.move(to: path)
        await phone.cut()
        #expect(await signalled(.health(.lost)))
        await #expect(throws: LinkFailure.notConnected) { try await session.requestKeyFrame() }
        if !phoneHeldIt { await phone.forgetSessions() }
        try await session.move(to: path)
        #expect(sink.pictures == ["config", "key 1", "config", "key 2"])
        #expect(await phone.held == [session.id])
        await session.close()
        var opened: [Bool] = []
        for await event in session.events {
            if case .opened(let answer) = event { opened.append(answer.resumed) }
            if case .soundFailed(let failure) = event { Issue.record(failure) }
        }
        #expect(opened == [false, phoneHeldIt])
    }

    @Test("A new path without a key frame is given up, and the old one goes on")
    func deadPath() async throws {
        try await session.move(to: phone.addPath())
        await phone.change { $0.answersHello = false }
        let dead = try await phone.addPath(.usb)
        let move = Task { try await session.move(to: dead) }
        #expect(await linkEventually { await phone.accepted == 4 })
        await phone.sendFrame()
        #expect(await sink.has("2"))
        clock.advance(LinkConnection.answerLimit)
        await #expect(throws: LinkFailure.silent(waitingFor: "an answer from \(dead)", after: .seconds(5))) { try await move.value }
        await phone.sendFrame()
        #expect(await sink.has("3"))
        #expect(await linkEventually { await phone.openConnections == 3 })
    }

    @Test("The newest move wins and the older one leaves nothing open")
    func twoMoves() async throws {
        try await session.move(to: phone.addPath())
        await phone.change { $0.answersHello = false }
        let dead = try await phone.addPath(.gateway)
        let first = Task { try await session.move(to: dead) }
        #expect(await linkEventually { await phone.accepted == 4 })
        await phone.change { $0.answersHello = true }
        try await session.move(to: phone.addPath(.usb))
        await #expect(throws: LinkFailure.cancelled) { try await first.value }
        #expect(await session.path?.kind == .usb)
        #expect(await linkEventually { await phone.openConnections == 3 })
    }

    @Test("Half a frame and then nothing: the session is lost, not broken")
    func halfFrame() async throws {
        let path = try await phone.addPath()
        try await session.move(to: path)
        await phone.sendRawVideo(Golden.frame(.videoFrame).dropLast(3))
        await phone.closeVideo()
        #expect(await signalled(.health(.lost)))
        #expect(await linkEventually { await phone.openConnections == 0 })
        try await session.move(to: path)
        #expect(sink.pictures == ["config", "key 1", "config", "key 2"])
    }

    @Test("A slow phone delays, it does not fail")
    func slow() async throws {
        await phone.change { $0.delay = .milliseconds(40) }
        try await session.move(to: phone.addPath())
        #expect(sink.pictures == ["config", "key 1"])
    }
}

extension LinkSessionTests {
    @Test("Closing ends the session on the phone and closes every connection")
    func closing() async throws {
        try await session.move(to: phone.addPath())
        await session.close()
        #expect(await linkEventually { await phone.openConnections == 0 })
        #expect(await phone.held.isEmpty)
        #expect(await signalled(.ended))
        await #expect(throws: LinkFailure.notConnected) { try await session.move(to: phone.addPath()) }
    }

    @Test("The phone refuses the session, or ends it")
    func refused() async throws {
        let path = try await phone.addPath()
        await phone.change { $0.openSessionFailure = Failure(code: .tooManySessions, detail: "8 are open") }
        await #expect(throws: LinkFailure.phone(.tooManySessions, "8 are open")) { try await session.move(to: path) }
        #expect(await linkEventually { await phone.openConnections == 0 })
        await phone.change { $0.openSessionFailure = nil }
        try await session.move(to: path)
        await phone.sendControl(SessionEnded(session: session.id, reason: .stoppedOnPhone))
        #expect(await signalled(.ended))
        #expect(await linkEventually { await phone.openConnections == 0 })
    }

    @Test("A slow network lowers the bit rate, and the pause survives a move")
    func bitRate() async throws {
        try await session.move(to: phone.addPath())
        try await session.setVideoPaused(true)
        await phone.sendControl(LinkReport(queuedBytes: 0, oldestQueuedMs: 300, droppedFrames: 0, bitRate: 8_000_000))
        #expect(await linkEventually { await phone.received.contains(.setBitRate(SetBitRate(bitsPerSecond: 4_000_000))) })
        try await session.move(to: phone.addPath(.usb))
        #expect(await linkEventually {
            let received = await phone.received
            return received.count { $0 == .setVideoPaused(SetVideoPaused(paused: true)) } == 2
                && received.count { $0 == .setBitRate(SetBitRate(bitsPerSecond: 4_000_000)) } == 2
        })
    }

    @Test("SessionEnded for another session closes the path")
    func wrongSession() async throws {
        try await session.move(to: phone.addPath())
        await phone.sendControl(SessionEnded(session: UUID(), reason: .displayLost))
        #expect(await signalled(.health(.lost)))
    }
}
