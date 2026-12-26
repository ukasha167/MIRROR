import Foundation

/// Keeps a sender under a rate. It sleeps on the thread that calls it.
package struct Pacer {
    private var windowStart = Date()
    private var windowBytes = 0
    private var lastRate: Int?

    package init() {}

    package mutating func sent(_ bytes: Int) { windowBytes += bytes }

    /// Sleeps until the bytes sent in this window fit `rate`. A new rate starts a new window.
    package mutating func wait(rate: Int?) {
        if rate != lastRate {
            lastRate = rate
            windowStart = Date()
            windowBytes = 0
        }
        guard let rate, rate > 0 else { return }
        let due = Double(windowBytes) / Double(rate)
        let elapsed = Date().timeIntervalSince(windowStart)
        if due > elapsed { Thread.sleep(forTimeInterval: due - elapsed) }
        // Restart the window each second so a slow stretch is not made up with a burst.
        if elapsed > 1 {
            windowStart = Date()
            windowBytes = 0
        }
    }
}
