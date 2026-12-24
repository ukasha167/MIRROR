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

    @Test("Held input keeps its order, and the oldest goes when it is too old or too much")
    func limits() {
        var held = HeldInput()
        for number in 0..<5 { held.add(Data([UInt8(number)]), now: .seconds(number)) }
        #expect(held.take(now: .seconds(4)) == [1, 2, 3, 4].map { Data([$0]) })
        #expect(held.take(now: .seconds(4)).isEmpty)
        let half = Data(count: HeldInput.byteLimit / 2)
        for message in [Data([1]), half, half, Data([2])] { held.add(message, now: .zero) }
        #expect(held.take(now: .zero) == [half, Data([2])])
    }
}
