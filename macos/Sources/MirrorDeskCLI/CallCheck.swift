import Foundation
import MirrorDesk
import MirrorLink
import MirrorRenderer

/// The sound of a call that runs on the phone now, over the link without a session: it takes both voices to the Mac for
/// four seconds, sends a quiet tone of 500 Hz as the Mac's voice, and gives the sound back. The other side hears the tone.
struct CallCheck {
    let adb: AdbClient
    let server: ScrcpyServer

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server)
        do {
            try await run(temporary.link)
        } catch {
            try? await temporary.remove()
            throw error
        }
        try await temporary.remove()
    }

    private func run(_ link: PhoneLink) async throws {
        let news = CallNews()
        let shares = Task {
            for await event in link.shares {
                if event == .connected { try? await link.share([AnswerCall(key: "check")]) }
                if case .message(let message) = event { news.received(message) }
            }
        }
        defer { shares.cancel() }
        let start = ContinuousClock.now
        while !news.isTalking {
            if news.hasFailed { throw CheckFailure("the phone gave no sound. Does a call run on it?") }
            guard ContinuousClock.now - start < .seconds(18) else { throw CheckFailure("18 s without the call's sound") }
            try await Task.sleep(for: .milliseconds(20))
        }
        print("ok: the call's sound came to the Mac \(ContinuousClock.now - start) after the link")
        for piece in 0..<200 {
            var pcm = Data()
            for at in 0..<320 {
                let sample = Int16(4_000 * sin(2 * Double.pi * 500 * Double(piece * 320 + at) / 16_000))
                withUnsafeBytes(of: sample.littleEndian) { pcm.append(contentsOf: $0) }
            }
            try await link.share([MacVoice(pcm: pcm)])
            try await Task.sleep(until: start + .milliseconds(piece * 20), clock: .continuous)
        }
        let (seconds, loudest) = news.sound
        guard seconds > 3 else { throw CheckFailure("only \(seconds) s of the other side came in 4 s") }
        print("PASS: \(seconds) s of the other side's voice, loudest sample \(loudest) of 32767")
    }
}

private final class CallNews: @unchecked Sendable {
    private let lock = NSLock()
    private var phase: CallPhase?
    private var samples = 0
    private var loudest = 0

    var isTalking: Bool { lock.withLock { phase == .talking } }
    var hasFailed: Bool { lock.withLock { phase == .failed || phase == .ended } }
    var sound: (seconds: Double, loudest: Int) { lock.withLock { (Double(samples) / 16_000, loudest) } }

    func received(_ message: LinkMessage) {
        lock.withLock {
            switch message {
            case .callState(let state): phase = state.phase
            case .callerVoice(let voice):
                samples += voice.pcm.count / 2
                voice.pcm.withUnsafeBytes { raw in
                    for at in stride(from: 0, to: raw.count - 1, by: 2) {
                        loudest = max(loudest, abs(Int(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: Int16.self)))))
                    }
                }
            default: break
            }
        }
    }
}
