import Foundation

/// Input that waits while the session changes its path. When the phone takes too long, the oldest
/// input goes first: the end of a gesture matters more than its start.
struct HeldInput: Sendable {
    static let byteLimit = 256 * 1024
    static let ageLimit = Duration.seconds(3)

    enum Input: Equatable {
        case control(Data)
        case openHome
        case tasks(TaskRequest)
        case screen(ScreenRequest)
        case apps(AppRequest)
        /// `old` goes to a helper that does not know `ResizeDisplay`.
        case resize(ResizeDisplay, old: Data)
        /// `old` goes to a helper that does not know the step's message: the same as plain touches.
        case trackpad(TrackpadStep, old: [Data])
        case text(TextInput)

        var isResize: Bool { if case .resize = self { true } else { false } }
        var size: Int {
            switch self {
            case .control(let data): data.count
            case .trackpad(_, let old): 32 + old.reduce(0) { $0 + $1.count }
            case .text(.edit(let edit)): 32 + edit.text.utf8.count
            default: 0
            }
        }
    }

    private var messages: [(time: Duration, input: Input)] = []
    private var bytes = 0

    mutating func add(_ input: Input, now: Duration) {
        messages.append((now, input))
        bytes += input.size
        trim(now: now)
    }

    /// Everything that is still worth sending, in the order it was added.
    mutating func take(now: Duration) -> [Input] {
        trim(now: now)
        defer { self = HeldInput() }
        return messages.map(\.input)
    }

    private mutating func trim(now: Duration) {
        var old = 0
        while old < messages.count, bytes > Self.byteLimit || messages[old].time + Self.ageLimit < now {
            bytes -= messages[old].input.size
            old += 1
        }
        let dropped = messages.prefix(old)
        messages.removeFirst(old)
        // The window still has its last size, however long ago it got it.
        if let last = dropped.last(where: \.input.isResize), !messages.contains(where: \.input.isResize) { messages.insert(last, at: 0) }
    }
}
