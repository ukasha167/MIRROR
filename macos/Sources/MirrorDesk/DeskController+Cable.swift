import MirrorLink

/// Follows the cable. The check every 5 s would leave the menu, the clipboard and file sending on a
/// cable that is gone until its next turn.
extension DeskController {
    private static let longestPause = Duration.seconds(60)

    /// Looks for the phone as soon as the adb server tells that a cable came or went. Runs until it is
    /// cancelled.
    ///
    /// It leaves out changes of phones on Wi-Fi: the search itself connects to them, and would start
    /// itself again.
    func followCable(_ adb: any AdbBridge, clock: any LinkClock = SystemLinkClock()) async {
        var known: Set<String>?
        var pause = Duration.seconds(1)
        while !Task.isCancelled {
            do {
                for try await list in adb.phones() {
                    pause = .seconds(1)
                    let now = Set(list.filter { $0.isOnCable && $0.state == "device" }.map(\.serial))
                    // The first list is no news: the app has just looked.
                    if let known, known != now { await refresh() }
                    known = now
                }
            } catch {
                // The adb server ended or did not start. The check every 5 s starts it again.
            }
            try? await clock.sleep(until: clock.now + pause)
            pause = min(pause * 2, Self.longestPause)
        }
    }
}
