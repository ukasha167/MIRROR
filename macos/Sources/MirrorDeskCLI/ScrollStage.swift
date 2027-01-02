import AppKit
import CoreMedia
import MirrorLink
import MirrorRenderer

/// What draws the list that the stage shows: the phone, or `MadeList` in this program.
protocol ScrollSource: AnyObject, Sendable {
    /// Size of the pictures.
    var size: CGSize { get }
    func trackpad(_ step: TrackpadStep, old: [Data])
}

/// A window with the parts that Mirror's own window uses for a picture: the view that takes the trackpad, the queue that follows
/// the screen, and the layer. It notes each picture when it comes and when it goes on the screen.
@MainActor
final class ScrollStage {
    /// Points. A phone's picture at the size of Mirror's window.
    static let width = 353.0

    struct Notes: Sendable {
        var pictures: [(drawn: Double, arrived: Double, rows: PictureRows?)] = []
        var shown: [ScrollStudy.Shown] = []
    }

    private struct Numbered: @unchecked Sendable {
        let number: Int
        let picture: CVPixelBuffer
    }

    /// Takes pictures from any thread.
    final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var notes = Notes()
        private var beat: PictureBeat<Numbered>?
        /// Reading the rows takes about 1 ms, which must not delay the picture.
        private let reader = DispatchQueue(label: "dev.mirror.rows", qos: .userInitiated)

        fileprivate init(_ frames: MirrorFrameSink) {
            beat = PictureBeat { [weak self] numbered in
                frames.submit(pixelBuffer: numbered.picture)
                let now = CACurrentMediaTime()
                self?.lock.withLock { self?.notes.shown.append(.init(time: now, picture: numbered.number)) }
            }
        }

        @MainActor fileprivate func follow(_ view: NSView) { beat?.follow(view) }

        func came(_ picture: CVPixelBuffer, drawn: Double) {
            let now = CACurrentMediaTime()
            let number = lock.withLock { () -> Int in
                notes.pictures.append((drawn, now, nil))
                return notes.pictures.count - 1
            }
            beat?.came(Numbered(number: number, picture: picture))
            let waiting = Numbered(number: number, picture: picture)
            reader.async { [self] in
                let rows = try? PictureRows(waiting.picture)
                lock.withLock { notes.pictures[waiting.number].rows = rows }
            }
        }

        /// All so far.
        func take() -> Notes {
            reader.sync {}
            return lock.withLock { notes }
        }

        fileprivate func close() { beat?.close() }
    }

    let view = MirrorSurfaceView(frame: .zero)
    let recorder: Recorder
    private let window: NSWindow
    /// The display must not go to sleep meanwhile.
    private let awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated], reason: "scroll-check")

    init() {
        Self.runApp()
        window = NSWindow(contentRect: CGRect(x: 60, y: 60, width: Self.width, height: Self.width * 2.16), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Scroll check"
        window.contentView = view
        view.fillsView = true
        recorder = Recorder(view.frames)
    }

    private static var runs = false

    /// A window gets its events from `NSApp.run()`, which must not block the main actor. So a timer starts it: inside a timer's call the
    /// main thread still takes the main actor's work. It goes on until the program ends.
    static func runApp() {
        guard !runs else { return }
        runs = true
        // Otherwise AppKit opens the words of the command line as files.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        NSApplication.shared.setActivationPolicy(.accessory)
        RunLoop.main.add(Timer(timeInterval: 0, repeats: false) { _ in MainActor.assumeIsolated { NSApp.run() } }, forMode: .common)
    }

    func open(_ source: any ScrollSource) {
        window.setContentSize(CGSize(width: Self.width, height: Self.width * source.size.height / source.size.width))
        view.videoSize = source.size
        view.onTrackpad = { [weak source] in source?.trackpad($0, old: $1) }
        // Also over an app in full screen: a covered window gets no beat.
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.orderFrontRegardless()
        recorder.follow(view)
    }

    /// Plays `gesture` as it was `sent`, and studies how the list moved. `gesture` is what the fingers did.
    func study(_ gesture: ScrollGesture, sent: ScrollGesture? = nil) async throws -> (study: ScrollStudy, detail: Double?) {
        let before = recorder.take()
        let (start, played) = try await ScrollPlayer(view: view).play(sent ?? gesture)
        // The phone's own fling after the last release.
        try await Task.sleep(for: .seconds(1.5))
        return Self.study(gesture.later(by: start), played, recorder.take(), from: before.pictures.count, scale: view.videoSize.width / view.bounds.width, beat: beat)
    }

    /// Notes what moves for as long as `work` runs.
    func watch(_ work: () async throws -> Void) async throws -> ScrollStudy {
        let before = recorder.take()
        try await work()
        try await Task.sleep(for: .seconds(1.5))
        return Self.study(ScrollGesture(steps: []), ScrollGesture(steps: []), recorder.take(), from: before.pictures.count, scale: 1, beat: beat).study
    }

    private var beat: Double {
        let rate = Double(window.screen?.maximumFramesPerSecond ?? 60)
        // `PictureBeat` takes every second refresh of a 120 Hz screen.
        return 1 / (rate > 60 ? 60 : max(rate, 1))
    }

    private static func study(_ hand: ScrollGesture, _ sent: ScrollGesture, _ notes: Notes, from first: Int, scale: Double, beat: Double) -> (study: ScrollStudy, detail: Double?) {
        let pictures = Array(notes.pictures.dropFirst(first))
        var moves: [Int?] = pictures.isEmpty ? [] : [0]
        var expected = 0
        for (last, next) in zip(pictures, pictures.dropFirst()) {
            let moved = last.rows.flatMap { last in next.rows?.moved(since: last, expected: expected) }
            moves.append(moved)
            expected = moved ?? expected
        }
        let study = ScrollStudy(
            hand: hand, sent: sent, scale: scale, pictures: zip(pictures, moves).map { .init(drawn: $0.drawn, arrived: $0.arrived, moved: $1) },
            shown: notes.shown.compactMap { $0.picture < first ? nil : .init(time: $0.time, picture: $0.picture - first) }, beat: beat)
        // How much of the detail of the still list is left while it moves fast.
        func middle(_ values: [Float]) -> Double? { values.isEmpty ? nil : Double(values.sorted()[values.count / 2]) }
        let marked = zip(pictures, moves).compactMap { picture, move in move.flatMap { move in picture.rows.map { (abs(move), $0.detail) } } }
        let (still, fast) = (middle(marked.filter { $0.0 <= 1 }.map(\.1)), middle(marked.filter { $0.0 >= 20 }.map(\.1)))
        return (study, still.flatMap { still in fast.map { $0 / still } })
    }

    func close() {
        recorder.close()
        window.close()
        ProcessInfo.processInfo.endActivity(awake)
    }
}
