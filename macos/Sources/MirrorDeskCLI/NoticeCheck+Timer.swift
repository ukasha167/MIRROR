import Foundation
import MirrorLink

extension NoticeCheck {
    /// Android 17's Clock puts all of this in metrics, and leaves title and text empty. Its phone app has to be Google's.
    func timer(_ link: PhoneLink, _ serial: String, _ news: NoticeNews) async throws {
        let clock = "com.google.android.deskclock", name = "Mirror check \(Int.random(in: 0..<100_000))"
        let extra = "android.intent.extra.alarm"
        try await shell(serial, "am start -a android.intent.action.SET_TIMER --ei \(extra).LENGTH 600 --es \(extra).MESSAGE '\(name)' --ez \(extra).SKIP_UI true \(clock)")
        let end = Date().addingTimeInterval(600)
        let runs = try await news.wait("a timer with its name") { $0.notices.last { $0.app == clock && $0.title == name } }
        guard runs.kind == .liveUpdate else { throw CheckFailure("the timer is no Live Update, but \(runs.kind)") }
        let off = Double(runs.chronometerEndMs) / 1_000 - end.timeIntervalSince1970
        guard abs(off) < 5 else { throw CheckFailure("the timer ends \(off) s from the time that it should") }
        let buttons = runs.actions.split(separator: "\n")
        print("ok: the timer came with its name, its end \((abs(off) * 10).rounded() / 10) s off, and \(buttons.count) buttons")

        guard let pause = buttons.firstIndex(of: "Pause") else { throw CheckFailure("no button Pause. Is the phone in English?") }
        try await link.share([NotificationAction(key: runs.key, index: UInt8(pause))])
        // The Clock gives it another name now, such as "Timer paused".
        let paused = try await news.wait("a paused timer") { $0.notices.last { $0.key == runs.key && $0.chronometerEndMs == 0 } }
        guard paused.liveStatus.hasPrefix("9:") || paused.liveStatus == "10:00" else { throw CheckFailure("the paused timer shows \(paused.liveStatus)") }
        let now = paused.actions.split(separator: "\n")
        print("ok: its button on the Mac paused it at \(paused.liveStatus). It is called \(paused.title), with \(now.joined(separator: " and "))")
        guard let reset = now.firstIndex(of: "Reset") else { throw CheckFailure("no button Reset") }
        try await link.share([NotificationAction(key: runs.key, index: UInt8(reset))])
        try await news.wait("the end of its notification") { $0.removed.contains(runs.key) }
        print("ok: reset from the Mac. The timer \(name) stays in the Clock. Delete it there")
    }
}
