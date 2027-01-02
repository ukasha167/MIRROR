import CoreVideo
import Foundation
import MirrorLink
import QuartzCore

/// A list that this program draws itself, in place of the phone: 60 times a second it moves by what the trackpad sent since the frame
/// before. It shows what the Mac's part of the way does alone, and whether `scroll-check` finds a fault.
final class MadeList: ScrollSource, @unchecked Sendable {
    let size = CGSize(width: 1080, height: 2340)
    /// From the frame to its arrival, as encoder, cable and decoder take.
    private let delay: Double
    private let onPicture: @Sendable (CVPixelBuffer, _ drawn: Double) -> Void
    private let lock = NSLock()
    /// Pixels that the content moved down, and how much of it is drawn.
    private var (place, drawn) = (0.0, 0)
    private var ended = false
    private let pool: CVPixelBufferPool
    /// One byte for each pixel of a page that repeats.
    private let page: [UInt8]
    private static let pageHeight = 9000

    init(delay: Double = 0.05, onPicture: @escaping @Sendable (CVPixelBuffer, _ drawn: Double) -> Void) throws {
        (self.delay, self.onPicture) = (delay, onPicture)
        let attributes = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferWidthKey: 1080,
            kCVPixelBufferHeightKey: 2340, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
        ] as CFDictionary
        var made: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, attributes, &made)
        guard let made else { throw CheckFailure("no memory for the made list") }
        pool = made
        page = Self.drawPage()
    }

    func start() {
        let thread = Thread { [self] in run() }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() { lock.withLock { ended = true } }

    func trackpad(_ step: TrackpadStep, old: [Data]) {
        guard case .scroll(let scroll) = step, scroll.action == .move else { return }
        lock.withLock { place += Double(Int32(bitPattern: scroll.dy)) / 256 }
    }

    private func run() {
        let out = DispatchQueue(label: "dev.mirror.made", qos: .userInteractive)
        // The first picture, for a window that has none.
        var isFirst = true
        var due = CACurrentMediaTime()
        while !lock.withLock({ ended }) {
            due += 1.0 / 60
            Thread.sleep(forTimeInterval: max(0, due - CACurrentMediaTime()))
            let now = lock.withLock { Int(place.rounded()) }
            // As on the phone, a list that stands still makes no picture.
            guard now != drawn || isFirst, let picture = draw(at: now) else { continue }
            (drawn, isFirst) = (now, false)
            nonisolated(unsafe) let ready = picture
            let time = due
            out.asyncAfter(deadline: .now() + delay) { [onPicture] in onPicture(ready, time) }
        }
    }

    private func draw(at place: Int) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let made, CVPixelBufferLockBaseAddress(made, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        guard let light = CVPixelBufferGetBaseAddressOfPlane(made, 0), let colour = CVPixelBufferGetBaseAddressOfPlane(made, 1) else { return nil }
        memset(colour, 128, CVPixelBufferGetBytesPerRowOfPlane(made, 1) * CVPixelBufferGetHeightOfPlane(made, 1))
        let (width, height, stride) = (Int(size.width), Int(size.height), CVPixelBufferGetBytesPerRowOfPlane(made, 0))
        page.withUnsafeBytes { page in
            for y in 0..<height {
                // The header stays.
                let line = y < 300 ? y : ((y - place) % Self.pageHeight + Self.pageHeight) % Self.pageHeight
                memcpy(light + y * stride, page.baseAddress! + line * width, width)
            }
        }
        return made
    }

    /// Lines of boxes in place of words, on white.
    private static func drawPage() -> [UInt8] {
        var page = [UInt8](repeating: 230, count: 1080 * pageHeight)
        var random = UInt64(11)
        func next(_ limit: Int) -> Int {
            random = random &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(random >> 33) % limit
        }
        for entry in 0..<(pageHeight / 180) {
            for (top, height, light) in [(36, 40, 40), (98, 28, 110)] {
                var x = 190
                for _ in 0..<(2 + next(3)) {
                    let end = min(x + 60 + next(200), 1060)
                    for y in 0..<height where y % 9 != 8 {
                        for column in x..<end where column % 11 < 7 { page[(entry * 180 + top + y) * 1080 + column] = UInt8(light) }
                    }
                    x = end + 20
                    if x > 980 { break }
                }
            }
        }
        return page
    }
}
