import AVFoundation
import Combine
import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink

@MainActor
final class SilentRing: CallRinging {
    var isRinging = false
    func start() { isRinging = true }
    func stop() { isRinging = false }
}

/// Calls that the user takes on the Mac, without a microphone, speakers or a phone.
@MainActor
@Suite("Calls on the Mac", .timeLimit(.minutes(1)))
struct MacCallsTests {
    @MainActor private final class FakeVoices: CallVoices {
        var allows = true
        var isMuted = false
        var isOpen = false
        var played = 0
        var heard: (@Sendable (Data) -> Void)?

        func mayListen() async -> Bool { allows }
        func start(heard: @escaping @Sendable (Data) -> Void) throws { (self.heard, isOpen) = (heard, true) }
        func play(_ pcm: Data) { played += 1 }
        func stop() { (isOpen, isMuted) = (false, false) }
    }

    @MainActor private final class Bench {
        let voices = FakeVoices()
        let ring = SilentRing()
        let center: ContinuityCenter
        var sent: [LinkMessageType] = []

        init(short: Duration = .seconds(20)) throws {
            let defaults = try #require(UserDefaults(suiteName: "mirror-calls-\(UUID().uuidString)"))
            center = ContinuityCenter(
                preferences: ContinuityPreferences(defaults: defaults),
                calls: MacCalls(voices: voices, limits: .init(answer: .seconds(20), ending: short, lost: short, note: short, gone: .milliseconds(20))), ring: ring)
            center.send = { [weak self] in self?.sent += $0.map(\.messageType) }
        }

        var calls: MacCalls { center.calls }

        func rings(_ key: String = "0|com.whatsapp|1|x|1", _ kind: NotificationKind = .call) {
            center.received(.phoneNotification(PhoneNotification(
                key: key, app: "com.whatsapp", appLabel: "WhatsApp", title: "Sara", text: "", timestampMs: UInt64(Date().timeIntervalSince1970 * 1000),
                kind: kind, clearable: false, replyLabel: "", actions: "", liveStatus: "", progress: 255, chronometerEndMs: 0,
                accentColor: 0, icon: Data(), redacted: false, quiet: false)))
        }

        func answer() async throws {
            center.answer(try #require(center.incomingCall))
            for _ in 0..<200 where !sent.contains(.answerCall) && calls.active?.phase == .connecting { try await Task.sleep(for: .milliseconds(5)) }
        }

        func phone(_ phase: CallPhase) { center.received(.callState(CallState(phase: phase))) }
    }

    @Test("The Mac rings until the call is answered, silenced, declined or gone")
    func rings() async throws {
        let bench = try Bench()
        bench.rings()
        #expect(bench.ring.isRinging)
        try await bench.answer()
        #expect(!bench.ring.isRinging)

        for action in [CallAction.silence, .decline] {
            let bench = try Bench()
            bench.rings()
            bench.center.sendCall(key: try #require(bench.center.incomingCall?.key), action: action)
            #expect(!bench.ring.isRinging)
        }

        let gone = try Bench()
        gone.rings("k")
        gone.center.received(.notificationRemoved(NotificationRemoved(key: "k")))
        #expect(!gone.ring.isRinging)

        let quiet = try Bench()
        quiet.center.preferences.callRingEnabled = false
        quiet.rings()
        #expect(!quiet.ring.isRinging && quiet.center.incomingCall != nil)
    }

    @Test("Both voices flow from the answer to the end of the call")
    func talks() async throws {
        let bench = try Bench()
        bench.rings()
        try await bench.answer()
        #expect(bench.sent.contains(.answerCall) && !bench.voices.isOpen, "no microphone before the phone is ready")
        bench.phone(.talking)
        #expect(bench.voices.isOpen)
        bench.center.received(.callerVoice(CallerVoice(pcm: Data(count: 640))))
        #expect(bench.voices.played == 1)
        bench.voices.heard?(Data(count: 640))
        for _ in 0..<200 where !bench.sent.contains(.macVoice) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(bench.sent.contains(.macVoice))
        bench.calls.toggleMute()
        #expect(bench.voices.isMuted)
        bench.phone(.ended)
        #expect(bench.calls.active == nil && !bench.voices.isOpen)
    }

    @Test("The call goes from the Mac when its notification goes, without a word about the sound")
    func endsWithItsNotification() async throws {
        let bench = try Bench()
        bench.rings("k")
        try await bench.answer()
        bench.rings("k", .ongoingCall)
        bench.phone(.talking)
        bench.rings("k2", .ongoingCall)
        bench.center.received(.notificationRemoved(NotificationRemoved(key: "k")))
        try await Task.sleep(for: .milliseconds(60))
        #expect(bench.voices.isOpen, "the app took a new notification for the same call")

        let ended = try Bench()
        ended.rings("k")
        try await ended.answer()
        ended.rings("k", .ongoingCall)
        ended.phone(.talking)
        ended.center.received(.notificationRemoved(NotificationRemoved(key: "k")))
        for _ in 0..<200 where ended.calls.active != nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(ended.calls.active == nil && !ended.voices.isOpen && ended.center.liveUpdates.isEmpty)
    }

    @Test("A call made in the phone's window on the Mac uses the Mac's microphone, and one made on the phone does not")
    func outgoing() async throws {
        let bench = try Bench()
        bench.rings("k", .ongoingCall)
        #expect(bench.calls.active == nil)
        bench.center.received(.notificationRemoved(NotificationRemoved(key: "k")))

        bench.center.lastInput = Date()
        bench.rings("k", .ongoingCall)
        #expect(bench.calls.active?.call.key == "k")
        for _ in 0..<200 where !bench.sent.contains(.answerCall) { try await Task.sleep(for: .milliseconds(5)) }
        bench.phone(.talking)
        #expect(bench.voices.isOpen)
    }

    @Test("The panel never sees an answered call without its state")
    func answerHasAStateAtOnce() throws {
        let bench = try Bench()
        bench.rings()
        let call = try #require(bench.center.incomingCall)
        var gap = false
        let watch = bench.center.$incomingCall.dropFirst().sink { if $0 == nil, bench.calls.active == nil { gap = true } }
        bench.center.answer(call)
        watch.cancel()
        #expect(!gap)
    }

    @Test("Hanging up closes the microphone at once")
    func hangsUp() async throws {
        let bench = try Bench()
        bench.rings()
        try await bench.answer()
        bench.phone(.talking)
        bench.calls.hangUp()
        #expect(bench.sent.last == .hangUpCall && !bench.voices.isOpen)
        bench.phone(.talking)
        #expect(!bench.voices.isOpen)
        bench.phone(.ended)
        #expect(bench.calls.active == nil)
    }

    @Test("Without the microphone the call is not answered")
    func noMicrophone() async throws {
        let bench = try Bench()
        bench.voices.allows = false
        bench.rings()
        try await bench.answer()
        #expect(bench.calls.active?.phase == .noMicrophone)
        #expect(!bench.sent.contains(.answerCall), "the caller would hear nothing")
    }

    @Test("A new connection takes the call along, and a lost one lets go of the microphone")
    func connections() async throws {
        let bench = try Bench(short: .milliseconds(50))
        bench.rings()
        try await bench.answer()
        bench.phone(.talking)
        bench.center.disconnected()
        bench.sent = []
        bench.center.connected()
        #expect(bench.sent.contains(.answerCall))
        bench.phone(.talking)
        try await Task.sleep(for: .milliseconds(120))
        #expect(bench.voices.isOpen)

        bench.center.disconnected()
        for _ in 0..<200 where bench.calls.active != nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(bench.calls.active == nil && !bench.voices.isOpen)
    }

    @Test("The microphone's sound becomes pieces of 20 ms at 16 kHz")
    func converts() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let converter = try #require(VoiceConverter(from: format, rate: 16_000))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800))
        buffer.frameLength = 4_800
        for at in 0..<4_800 { buffer.floatChannelData?[0][at] = 0.5 * sinf(Float(at) * 2 * .pi * 440 / 48_000) }
        let pieces = (0..<10).flatMap { _ in converter.pieces(of: buffer) }
        #expect(pieces.allSatisfy { $0.count == 640 })
        #expect((48...50).contains(pieces.count), "one second")
        let loudest = pieces.joined().chunked().map { abs(Int($0)) }.max() ?? 0
        #expect((15_000...18_000).contains(loudest))
        #expect(MacVoices.stereo(Data([1, 2, 3, 4])) == Data([1, 2, 1, 2, 3, 4, 3, 4]))
    }
}

private extension Sequence where Element == UInt8 {
    func chunked() -> [Int16] {
        let bytes = Array(self)
        return stride(from: 0, to: bytes.count - 1, by: 2).map { Int16(bitPattern: UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8) }
    }
}
