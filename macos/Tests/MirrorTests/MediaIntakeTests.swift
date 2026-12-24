import Foundation
import Testing
@testable import MirrorLink

/// Stops in the second picture until the test lets it go.
private final class SlowSink: LinkMediaSink, @unchecked Sendable {
    let log = LinkBox<[String]>([])
    let mayGoOn = DispatchSemaphore(value: 0)

    func videoConfig(_ config: VideoConfig) {}
    func videoFrame(_ frame: VideoFrame) {
        log.edit { $0.append("picture") }
        if !frame.keyFrame { mayGoOn.wait() }
    }
    func audioConfig(_ config: AudioConfig) { log.edit { $0.append("sound config") } }
    func audioPacket(_ packet: AudioPacket) { log.edit { $0.append("sound") } }
}

@Suite("Picture and sound of a session", .timeLimit(.minutes(1)))
struct MediaIntakeTests {
    @Test("Sound that waited for a slow picture does not play after the session ended")
    func nothingAfterTheEnd() async throws {
        let phone = try LinkFakePhone(mac: MacIdentity())
        let sink = SlowSink()
        let session = LinkSession(.test(audio: .pcm), credentials: try phone.credentials(), sink: sink, clock: LinkTestClock())
        try await session.move(to: phone.addPath())
        #expect(await linkEventually { sink.log.value.contains("sound config") })
        await phone.sendFrame()
        #expect(await linkEventually { sink.log.value.count { $0 == "picture" } == 2 })
        await phone.sendSound()
        // Until the sound's thread waits for the picture's.
        try await Task.sleep(for: .milliseconds(100))
        await session.close()
        let atTheEnd = sink.log.value
        sink.mayGoOn.signal()
        try await Task.sleep(for: .milliseconds(100))
        #expect(sink.log.value == atTheEnd)
    }
}
