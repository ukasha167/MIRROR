import Foundation
import Testing
@testable import MirrorLink

/// What must not get lost while a session changes its path.
@Suite("Link session on the move", .timeLimit(.minutes(1)))
struct LinkMoveTests {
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

    /// Sends numbered input, each once, until `work` ends. Returns what was sent.
    private func typing(during work: () async throws -> Void) async throws -> [Data] {
        let isDone = LinkBox(false)
        let typing = Task { [session] in
            var sent: [Data] = []
            while !isDone.value {
                let message = Data(bigEndian: UInt32(sent.count))
                try await session.sendControl(message)
                sent.append(message)
                try await Task.sleep(for: .microseconds(300))
            }
            return sent
        }
        try await work()
        try await Task.sleep(for: .milliseconds(20))
        isDone.value = true
        return try await typing.value
    }

    @Test("Input sent once during three moves arrives once and in order")
    func inputDuringMoves() async throws {
        try await session.move(to: phone.addPath())
        await phone.change { $0.delay = .milliseconds(30) }
        let sent = try await typing {
            for kind in [LinkPath.Kind.usb, .lastAddress, .usb] { try await session.move(to: phone.addPath(kind)) }
        }
        #expect(sent.count > 50)
        #expect(await linkEventually { await phone.input.count >= sent.count })
        #expect(await phone.input == sent)
    }

    @Test("Input still on its way on a slow old path arrives before the session moves to a fast one")
    func slowOldPath() async throws {
        try await session.move(to: phone.addPath())
        let usb = try await phone.addPath(.usb)
        await phone.change { $0.inputDelay = .milliseconds(10) }
        let sent = (0..<10).map { Data([UInt8($0)]) }
        for message in sent { try await session.sendControl(message) }
        try await session.move(to: usb)
        #expect(await phone.input == sent)
    }

    @Test("Input during a move that the phone refuses arrives on the old path")
    func inputDuringFailedMove() async throws {
        try await session.move(to: phone.addPath())
        await phone.change {
            $0.delay = .milliseconds(20)
            $0.openSessionFailure = Failure(code: .displayFailed, detail: "no")
        }
        let sent = try await typing {
            await #expect(throws: LinkFailure.phone(.displayFailed, "no")) { try await session.move(to: phone.addPath(.usb)) }
        }
        #expect(await linkEventually { await phone.input.count >= sent.count })
        #expect(await phone.input == sent)
        #expect(await session.path?.kind == .lastAddress)
    }

    @Test("The old path went silent without closing, and the display is empty: the new path stays")
    func silentOldPath() async throws {
        let old = try await phone.addPath()
        try await session.move(to: old)
        #expect(await linkEventually { await session.roundTrip != nil })
        await phone.silence(old)
        for _ in 0..<2 {
            #expect(await linkEventually { clock.waits.contains { $0 <= clock.now + .seconds(1) } })
            clock.advance(.seconds(1))
        }
        #expect(await linkEventually { signals.value.last == .health(.lost) })
        await phone.change { $0.sendsKeyFrames = false }
        let new = try await phone.addPath(.usb)
        let move = Task { try await session.move(to: new) }
        let limit = clock.now + LinkSession.keyFrameLimit
        #expect(await linkEventually { await session.next != nil && clock.waits.contains(limit) })
        clock.advance(LinkSession.keyFrameLimit)
        try await move.value
        #expect(await session.path == new)
        try await session.sendControl(Data([9]))
        #expect(await linkEventually { await phone.input == [Data([9])] })
        await phone.sendFrame(key: true)
        #expect(await linkEventually { sink.pictures == ["config", "key 1", "config", "key 2"] })
    }

    @Test("Home pressed during a move opens once, in order with the input around it")
    func homeDuringMove() async throws {
        try await session.move(to: phone.addPath())
        await phone.change { $0.delay = .milliseconds(30) }
        let usb = try await phone.addPath(.usb)
        async let move: Void = session.move(to: usb)
        #expect(await linkEventually { await session.held != nil })
        try await session.sendControl(Data([1]))
        try await session.openHome()
        try await session.sendControl(Data([2]))
        try await move
        #expect(await linkEventually { await phone.input.count == 2 })
        let order = await phone.received.map(\.payload.messageType).filter { [.scrcpyControl, .openHome].contains($0) }
        #expect(order == [.scrcpyControl, .openHome, .scrcpyControl])
    }

    @Test("Held input keeps its order, and the oldest goes when it is too old or too much")
    func limits() {
        var held = HeldInput()
        for number in 0..<5 { held.add(.control(Data([UInt8(number)])), now: .seconds(number)) }
        #expect(held.take(now: .seconds(4)) == [1, 2, 3, 4].map { .control(Data([$0])) })
        #expect(held.take(now: .seconds(4)).isEmpty)
        let half = Data(count: HeldInput.byteLimit / 2)
        for message in [Data([1]), half, half, Data([2])] { held.add(.control(message), now: .zero) }
        #expect(held.take(now: .zero) == [.control(half), .control(Data([2]))])
    }

    @Test("The last size of the window is held for as long as the move takes")
    func heldSize() {
        func size(_ width: UInt16) -> HeldInput.Input { .resize(ResizeDisplay(width: width, height: 1000, dpi: 240), old: Data()) }
        var held = HeldInput()
        for (second, input) in [(0, size(500)), (0, size(600)), (1, .control(Data([1]))), (8, .control(Data([2])))] { held.add(input, now: .seconds(second)) }
        #expect(held.take(now: .seconds(9)) == [size(600), .control(Data([2]))])
        for (second, width) in [(0, 500), (9, 700)] as [(Int, UInt16)] { held.add(size(width), now: .seconds(second)) }
        #expect(held.take(now: .seconds(10)) == [size(700)])
    }
}
