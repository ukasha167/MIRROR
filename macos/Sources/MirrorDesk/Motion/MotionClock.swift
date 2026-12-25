import AppKit
import QuartzCore

/// Calls `onStep` once for each refresh of the screen while something moves, and not at all while nothing does.
@MainActor
final class MotionClock: NSObject {
    /// Moves everything on by some seconds. False when all rests: the clock then stops.
    var onStep: (CGFloat) -> Bool = { _ in false }
    private weak var view: NSView?
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    /// Tests move the time themselves with `advance`.
    var isManual = false
    private(set) var runs = false

    private static let longestStep: CFTimeInterval = 0.05
    /// More steps than any animation has.
    private static let limit = 2_000

    init(_ view: NSView) { self.view = view }

    func run() {
        guard !runs else { return }
        runs = true
        if isManual { return }
        guard let window = view?.window, window.isVisible, let screen = window.screen ?? NSScreen.main else { return finish() }
        last = CACurrentMediaTime()
        // The screen's, not the view's: that one stops in a covered window, and what waits for the end would hang.
        let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let time = min(max(link.targetTimestamp - last, 0), Self.longestStep)
        last = link.targetTimestamp
        step(time)
    }

    private func step(_ time: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let goesOn = onStep(time)
        CATransaction.commit()
        if !goesOn { stop() }
    }

    /// Nobody sees it, so everything is at its end at once.
    private func finish() {
        for _ in 0..<Self.limit where runs { step(0.05) }
        stop()
    }

    func stop() {
        link?.invalidate()
        link = nil
        runs = false
    }

    /// For tests.
    func advance(_ seconds: CGFloat, step: CGFloat = 1 / 60) {
        var left = seconds
        while left > 0.0001, runs {
            self.step(min(step, left))
            left -= step
        }
    }
}
