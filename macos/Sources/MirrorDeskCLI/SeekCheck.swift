import Foundation
import MirrorDesk
import MirrorLink
import Synchronization

/// Moves the song that is paused on the phone, as a hand on the Mac's slider does, asks Android where the player is, and
/// puts the song back. Needs a paused song. Prints no title.
struct SeekCheck {
    let adb: AdbClient
    let server: ScrcpyServer

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server)
        do {
            try await run(temporary.link, temporary.phone.serial)
        } catch {
            try? await temporary.remove()
            throw error
        }
        try await temporary.remove()
        print("PASS: the player on the phone follows the Mac's slider")
    }

    private func run(_ link: PhoneLink, _ serial: String) async throws {
        let news = Mutex<NowPlaying?>(nil)
        let shares = Task {
            for await event in link.shares {
                if event == .connected { try? await link.share([WatchContinuity(on: true)]) }
                if case .message(.nowPlaying(let song)) = event { news.withLock { $0 = song } }
            }
        }
        defer { shares.cancel() }
        let song = try await wait("what plays. Has Mirror notification access on the phone?") { news.withLock { $0 } }
        guard song.active, !song.playing, song.durationMs > 30_000 else { throw CheckFailure("open a song on the phone, pause it, and run this again") }
        let old = song.positionMs, new = old > 15_000 ? old - 10_000 : old + 10_000
        do {
            for (name, place) in [("moved", new), ("put back", old)] {
                let start = ContinuousClock.now
                try await link.share([SeekMedia(positionMs: place)])
                _ = try await wait("the song at its new place") { news.withLock { near($0?.positionMs, place) ? true : nil } }
                let took = ContinuousClock.now - start
                guard try await positions(serial).contains(where: { near($0, place) }) else { throw CheckFailure("Android has the player elsewhere") }
                print("ok: \(name) to second \(place / 1000), and the phone said so after \(took)")
            }
        } catch {
            try? await link.share([SeekMedia(positionMs: old)])
            throw error
        }
        try await link.share([WatchContinuity(on: false)])
    }

    /// A player goes to the next picture or packet of sound, not to the millisecond.
    private func near(_ place: UInt64?, _ wanted: UInt64) -> Bool { place.map { abs(Int64($0) - Int64(wanted)) < 1_500 } ?? false }

    private func positions(_ serial: String) async throws -> [UInt64] {
        let dump = try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell", "dumpsys", "media_session"]).stdout
        return dump.matches(of: /state=PlaybackState \{state=[A-Z]*\(?\d+\)?, position=(\d+)/).compactMap { UInt64($0.1) }
    }

    private func wait<Value>(_ name: String, _ find: () -> Value?) async throws -> Value {
        for _ in 0..<1_000 {
            if let value = find() { return value }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CheckFailure("10 s without \(name)")
    }
}
