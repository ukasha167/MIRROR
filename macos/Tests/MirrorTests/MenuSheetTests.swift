import Foundation
import MirrorLink
import Testing
@testable import MirrorDesk

@MainActor
@Suite("Sheets of the menu bar")
struct MenuSheetTests {
    private final class Sink: NowPlayingSink {
        var onCommand: ((MediaAction) -> Void)?
        var onSeek: ((TimeInterval) -> Void)?
        var last: NowPlayingItem?
        func update(_ item: NowPlayingItem?) { last = item }
    }

    private func song(_ duration: UInt64) -> LinkMessage {
        .nowPlaying(NowPlaying(active: true, playing: false, app: "a", appLabel: "Music", title: "Song", artist: "", album: "",
                               durationMs: duration, positionMs: 5_000, artwork: Data()))
    }

    private func center(_ sink: Sink) throws -> ContinuityCenter {
        let defaults = try #require(UserDefaults(suiteName: "mirror-sheet-\(UUID().uuidString)"))
        return ContinuityCenter(preferences: ContinuityPreferences(defaults: defaults), nowPlayingSink: sink)
    }

    @Test("a moved song shows its new place at once, and the phone hears it")
    func seek() throws {
        let sink = Sink(), center = try center(sink)
        var sent: [LinkMessage] = []
        center.send = { sent += $0.compactMap { try? FrameReader.decodeOne($0) } }
        center.received(song(200_000))
        center.seekMedia(to: 61.5)
        #expect(sent == [.seekMedia(SeekMedia(positionMs: 61_500))])
        #expect(center.nowPlaying?.position == 61.5 && sink.last?.position == 61.5)
        sink.onSeek?(900)
        #expect(sent.last == .seekMedia(SeekMedia(positionMs: 200_000)), "never past the end")
        // The player did not go there, and the phone says so.
        center.received(song(200_000))
        #expect(center.nowPlaying?.position == 5)
    }

    @Test("a live programme and no song at all have no place to go to")
    func noSeek() throws {
        let center = try center(Sink())
        var count = 0
        center.send = { count += $0.count }
        center.seekMedia(to: 10)
        center.received(song(0))
        center.seekMedia(to: 10)
        center.received(song(200_000))
        center.seekMedia(to: .nan)
        #expect(count == 0)
    }

    @Test("the second under the hand")
    func place() {
        #expect(SongProgress.place(50, of: 200, in: 240) == 60)
        #expect(SongProgress.place(-9, of: 200, in: 240) == 0 && SongProgress.place(300, of: 200, in: 240) == 240)
        #expect(SongProgress.place(5, of: 0, in: 240) == 0)
    }

    @Test("a sheet does not say the same twice")
    func badge() {
        func update(_ text: String, _ status: String) -> LiveUpdateItem {
            LiveUpdateItem(notice: PhoneNoticeItem(message: PhoneNotification(
                key: "k", app: "a", appLabel: "A", title: "Sara", text: text, timestampMs: 0, kind: .ongoingCall, clearable: false, replyLabel: "",
                actions: "", liveStatus: status, progress: 255, chronometerEndMs: 0, accentColor: 0, icon: Data(), redacted: false, quiet: true)))
        }
        #expect(update("Ongoing call via Example", "Ongoing call via Example").badge() == nil)
        #expect(update("Silver Prius", "4 min").badge() == "4 min")
        #expect(update("Silver Prius", "").badge() == nil, "the title is there already")
    }

    @Test("the window of a sheet has room for its shadow, and none over the icon")
    func room() {
        let icon = CGRect(x: 600, y: 876, width: 30, height: 24)
        let place = GlassSheet.place(CGSize(width: 312, height: 160), under: icon, on: CGRect(x: 0, y: 0, width: 1440, height: 900))
        let window = GlassSheet.frame(around: place)
        #expect(window.maxY <= icon.minY && window.contains(place))
        if #available(macOS 26.0, *) { #expect(window.minX < place.minX - 20 && window.minY < place.minY - 20) }
    }
}
