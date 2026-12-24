import Foundation
import os

/// Brings picture and sound from the connections to the sink, on the threads where they arrive.
/// The session hears of it only when something changes: a new route, a silence that ends, a closed
/// connection. At 60 pictures a second, a turn of the session for each one is a fifth of the work.
final class MediaIntake: @unchecked Sendable {
    private struct Pulse {
        var lastHeard = Duration.zero
        var reportsNext = false
        var isClosed = false
    }

    private let sink: any LinkMediaSink
    private let clock: any LinkClock
    /// Held during a call of the sink, so that calls come one at a time. The session never takes it:
    /// a thread that holds it may wait for the session.
    private let lock = NSLock()
    private var gate = MediaGate()
    private let pulse = OSAllocatedUnfairLock(initialState: Pulse())

    init(sink: any LinkMediaSink, clock: any LinkClock) {
        self.sink = sink
        self.clock = clock
    }

    /// When the last message of any route arrived.
    var lastHeard: Duration { pulse.withLock { $0.lastHeard } }

    /// True: the session wants to know about the next message.
    func reportsNext(_ wanted: Bool) { pulse.withLock { $0.reportsNext = wanted } }

    /// Nothing reaches the sink any more, but for a call that runs now.
    func close() { pulse.withLock { $0.isClosed = true } }

    /// Reads `connection` to its end for route `number`.
    func read(_ connection: LinkConnection, _ number: Int, for session: LinkSession) {
        connection.readAll { [weak session] message throws(LinkFailure) in
            try self.receive(message, from: number, for: session)
        } ended: { [weak session] failure in
            Task { await session?.closed(connection.channel, number, failure) }
        }
    }

    private func receive(_ message: LinkMessage, from number: Int, for session: LinkSession?) throws(LinkFailure) {
        switch message {
        case .videoConfig, .videoFrame, .audioConfig, .audioPacket: break
        default: throw .unexpected(message.payload.messageType, expected: "picture or sound")
        }
        let now = clock.now
        let reports = pulse.withLock { pulse in
            defer { pulse.reportsNext = false }
            pulse.lastHeard = max(pulse.lastHeard, now)
            return pulse.reportsNext
        }
        if reports { Task { [lastHeard] in await session?.heardMedia(at: lastHeard) } }

        lock.lock()
        defer { lock.unlock() }
        // Only now, because the session may have ended while another thread held the lock.
        if pulse.withLock({ $0.isClosed }) { throw .cancelled }
        var changed = gate
        let outputs = changed.pass(message, from: number)
        guard case .tookOver? = outputs.first else {
            gate = changed
            return outputs.forEach(deliver)
        }
        // The old route delivers until the session has agreed, because it may have given this one up.
        guard Self.wait(for: { [self] in
            await session?.takeOver(number) { outputs.forEach(deliver) } ?? false
        }) else { throw .cancelled }
        gate = changed
    }

    private func deliver(_ output: MediaGate.Output) {
        switch output {
        case .tookOver: break
        case .videoConfig(let config): sink.videoConfig(config)
        case .videoFrame(let frame): sink.videoFrame(frame)
        case .audioConfig(let config): sink.audioConfig(config)
        case .audioPacket(let packet): sink.audioPacket(packet)
        }
    }

    /// Blocks this thread, which belongs to one connection, until the session has answered.
    private static func wait(for answer: @escaping @Sendable () async -> Bool) -> Bool {
        let result = OSAllocatedUnfairLock(initialState: false)
        let done = DispatchSemaphore(value: 0)
        Task(priority: .userInitiated) {
            let answer = await answer()
            result.withLock { $0 = answer }
            done.signal()
        }
        done.wait()
        return result.withLock { $0 }
    }
}

extension LinkSession {
    /// The first key frame of route `number` is here. `deliver` runs before `move` returns. False
    /// when the session has given that route up.
    func takeOver(_ number: Int, with deliver: @Sendable () -> Void) -> Bool {
        guard !hasEnded, number == next?.number || number == current?.number else { return false }
        deliver()
        takeOver(number)
        return true
    }

    /// Picture or sound arrived after a silence.
    func heardMedia(at time: Duration) {
        guard !hasEnded, current != nil else { return }
        beat.heardMedia(at: time)
        signalHealth()
    }
}
