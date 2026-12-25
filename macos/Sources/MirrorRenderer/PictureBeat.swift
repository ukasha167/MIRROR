import AppKit
import QuartzCore

/// Hands pictures on with the refresh of the screen, from a short queue (`PictureQueue`).
///
/// It has a thread of its own, so a busy main thread delays no picture. When the screen gives no beat, as for a
/// covered window, pictures go on at once.
package final class PictureBeat<Picture>: @unchecked Sendable {
    /// Without a beat for this long, the screen gives none.
    private static var patience: Double { 0.1 }

    private let show: @Sendable (Picture) -> Void
    private let now: @Sendable () -> Double

    private let lock = NSLock()
    private var queue = PictureQueue<Picture>()
    private var lastBeat = 0.0
    /// The screen gave a beat lately, or was not asked for one since.
    private var isAlive = false
    private var isWatched = false
    private var closed = false
    private var late = 0
    private var clock: ScreenBeat?

    /// Held while pictures go on, so that they keep their order whichever thread brings them.
    private let order = NSLock()

    /// `show` runs on any thread, one picture at a time.
    package init(now: @escaping @Sendable () -> Double = CACurrentMediaTime, show: @escaping @Sendable (Picture) -> Void) {
        (self.now, self.show) = (now, show)
    }

    deinit { clock?.stop() }

    /// Follows the screen that `view` is on.
    @MainActor package func follow(_ view: NSView) {
        let clock = ScreenBeat(view) { [weak self] time, length in self?.beat(time, length: length) ?? false }
        let old = lock.withLock {
            defer { if !closed { self.clock = clock } }
            return closed ? clock : self.clock
        }
        old?.stop()
    }

    /// Drops what waits, and all that still comes.
    package func close() {
        let clock = lock.withLock {
            closed = true
            _ = queue.takeAll()
            defer { self.clock = nil }
            return self.clock
        }
        clock?.stop()
    }

    package func came(_ picture: Picture) {
        let (clock, waits) = lock.withLock { () -> (ScreenBeat?, Bool) in
            guard !closed else { return (nil, true) }
            let starts = queue.isResting
            if starts { lastBeat = now() }
            queue.add(picture)
            if isAlive { watch() }
            return (starts || !isAlive ? clock : nil, isAlive)
        }
        clock?.run()
        if !waits { showAll() }
    }

    /// One refresh of the screen. False: nothing moves, so no more are needed until the next picture.
    func beat(_ time: Double, length: Double) -> Bool {
        order.withLock {
            let (picture, goesOn) = lock.withLock { () -> (Picture?, Bool) in
                if isAlive, !queue.isResting, time - lastBeat > length * 1.5 { late += 1 }
                (lastBeat, isAlive) = (time, true)
                let picture = queue.next()
                return (picture, !queue.isResting)
            }
            if let picture { show(picture) }
            return goesOn
        }
    }

    /// What the queue counted, and the beats that came late.
    package var count: (shown: Int, repeated: Int, dropped: Int, late: Int) {
        lock.withLock { (queue.count.shown, queue.count.repeated, queue.count.dropped, late) }
    }

    /// The last pictures before a rest must not wait for a beat that never comes. Called under `lock`.
    private func watch() {
        guard !isWatched else { return }
        isWatched = true
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + Self.patience) { [weak self] in self?.look() }
    }

    func look() {
        let isLost = lock.withLock {
            isWatched = false
            guard !closed, isAlive, !queue.isEmpty else { return false }
            if now() - lastBeat > Self.patience { isAlive = false } else { watch() }
            return !isAlive
        }
        if isLost { showAll() }
    }

    private func showAll() {
        order.withLock {
            for picture in lock.withLock({ queue.takeAll() }) { show(picture) }
        }
    }
}

/// Calls `onBeat` for each refresh of the screen, on a thread of its own, until it answers false. `run` starts it again.
private final class ScreenBeat: NSObject, @unchecked Sendable {
    /// Mirror's display on the phone runs at this rate. A faster screen gives every second refresh.
    private static let rate = CAFrameRateRange(minimum: 50, maximum: 60, preferred: 60)

    private let onBeat: (_ time: Double, _ length: Double) -> Bool
    private var link: CADisplayLink?
    private let loop: CFRunLoop

    @MainActor init(_ view: NSView, onBeat: @escaping (_ time: Double, _ length: Double) -> Bool) {
        self.onBeat = onBeat
        nonisolated(unsafe) var loop: CFRunLoop?
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            loop = CFRunLoopGetCurrent()
            // A loop with nothing in it ends at once.
            RunLoop.current.add(NSMachPort(), forMode: .common)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "dev.mirror.beat"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        self.loop = loop!
        super.init()
        // The view's link follows its window to another screen.
        let link = view.displayLink(target: self, selector: #selector(beat(_:)))
        link.preferredFrameRateRange = Self.rate
        link.isPaused = true
        self.link = link
        nonisolated(unsafe) let added = link
        perform { added.add(to: .current, forMode: .common) }
    }

    func run() { perform { [self] in link?.isPaused = false } }

    /// For good. The link holds this object until then.
    func stop() {
        perform { [self] in
            link?.invalidate()
            link = nil
            CFRunLoopStop(CFRunLoopGetCurrent())
        }
    }

    @objc private func beat(_ link: CADisplayLink) {
        if !onBeat(CACurrentMediaTime(), link.targetTimestamp - link.timestamp) { link.isPaused = true }
    }

    private func perform(_ work: @escaping () -> Void) {
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue, work)
        CFRunLoopWakeUp(loop)
    }
}
