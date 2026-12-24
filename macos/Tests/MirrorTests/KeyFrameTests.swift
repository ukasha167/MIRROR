import Foundation
import Testing
@testable import MirrorRenderer

struct KeyFrameGateTests {
    @Test("Nothing decodes before the first key frame, nor after a loss until the next one")
    func runs() {
        var gate = KeyFrameGate()
        let first = [false, true, false].map { gate.admit(isKey: $0) }
        #expect(first == [nil, 1, 1])
        #expect(gate.mayShow(run: 1))
        let ended = gate.lose(run: 1)
        #expect(ended && !gate.mayShow(run: 1))
        let later = [false, true, false].map { gate.admit(isKey: $0) }
        #expect(later == [nil, 2, 2])
        #expect(gate.mayShow(run: 2))
    }

    @Test("A late error from an old run does not stop the new one")
    func lateError() {
        var gate = KeyFrameGate()
        _ = [true, true].map { gate.admit(isKey: $0) }
        let ended = gate.lose(run: 1)
        #expect(!ended && gate.mayShow(run: 2) && !gate.mayShow(run: 1))
        let next = gate.admit(isKey: false)
        #expect(next == 2)
    }

    @Test("After a restart of the encoder, pictures still in the decoder are good")
    func restart() {
        var gate = KeyFrameGate()
        _ = gate.admit(isKey: true)
        gate.restart()
        #expect(gate.needsKeyFrame && gate.mayShow(run: 1))
        let next = gate.admit(isKey: false)
        #expect(next == nil)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct KeyFrameRequesterTests {
    final class Count: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func add() { lock.withLock { value += 1 } }
        var now: Int { lock.withLock { value } }
    }

    private func requester(_ count: Count) -> KeyFrameRequester {
        KeyFrameRequester(interval: .milliseconds(200), queue: DispatchQueue(label: "test")) { count.add() }
    }

    @Test("Many losses at once send one request, and a second only if no key frame came")
    func limit() async throws {
        let count = Count()
        let keyFrames = requester(count)
        for _ in 0..<50 { keyFrames.request() }
        #expect(count.now == 1)
        #expect(await eventually { count.now == 2 })
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(count.now == 2)
    }

    @Test("A key frame ends the waiting")
    func arrived() async throws {
        let count = Count()
        let keyFrames = requester(count)
        keyFrames.request()
        keyFrames.request()
        keyFrames.keyFrameArrived()
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(count.now == 1)
        keyFrames.request()
        #expect(count.now == 2)
    }
}
