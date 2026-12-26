/// The pictures of the screens that lie under the one in front, by app. The phone tells only how many there are.
///
/// A new screen slides in before the phone's news about it comes. So the picture is the one from just before the
/// user's last click or key, which is what opened it.
struct ScreenHistory<Picture> {
    /// A picture takes about 4 MB.
    static var most: Int { 8 }

    private struct Kept {
        let task: UInt32
        /// 1 is the first screen of the app.
        let level: Int
        let picture: Picture
    }

    /// The oldest first.
    private var kept: [Kept] = []
    private var screens: [UInt32: Int] = [:]
    private var last: (task: UInt32, picture: Picture)?

    /// The user clicks or types, and `task` still shows `picture`.
    mutating func pressed(_ task: UInt32, _ picture: Picture) { last = (task, picture) }

    mutating func changed(_ task: UInt32, screens now: Int) {
        let old = screens.updateValue(now, forKey: task)
        kept.removeAll { $0.task == task && $0.level >= now }
        // The first news about an app says nothing about how it got there.
        guard let old, now > old, let last, last.task == task else { return }
        kept += (old..<now).map { Kept(task: task, level: $0, picture: last.picture) }
        kept.removeFirst(max(0, kept.count - Self.most))
    }

    /// What Back shows, when it was seen.
    func previous(of task: UInt32) -> Picture? {
        guard let now = screens[task] else { return nil }
        return kept.last { $0.task == task && $0.level == now - 1 }?.picture
    }
}
