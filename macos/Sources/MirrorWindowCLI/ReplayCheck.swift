import AppKit
import CoreVideo
import MirrorRenderer

struct ReplayFailure: Error, CustomStringConvertible { let description: String }

/// Plays saved arrival times (`MIRROR_FRAMES_FILE` of `mirror-desk frames-check`) into a small window on this Mac, through the
/// queue and the refresh of the real screen. Needs no phone. The window must stay visible meanwhile.
struct ReplayCheck {
    let file: URL

    @MainActor func callAsFunction() async throws {
        let times = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").compactMap {
            $0.split(separator: "\t").first.flatMap { Double($0) }
        }
        guard let first = times.first, times.count > 100 else { throw ReplayFailure(description: "\(file.path) has fewer than 100 pictures") }
        let window = NSWindow(contentRect: CGRect(x: 40, y: 40, width: 200, height: 430), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Replay"
        let view = MirrorSurfaceView(frame: .zero)
        window.contentView = view
        window.orderFrontRegardless()
        let frames = view.frames
        let pictures = try (0..<8).map { try Self.picture(UInt8(40 + $0 * 20)) }
        let beat = PictureBeat<CVPixelBuffer> { frames.submit(pixelBuffer: $0) }
        beat.follow(view)
        // The first picture wakes the refresh. It goes on at once, so it is not counted.
        beat.came(pictures[0])
        try await wait(until: CACurrentMediaTime() + 1)

        let start = CACurrentMediaTime() + 0.5
        nonisolated(unsafe) let surfaces = pictures
        let feeder = Thread {
            for (index, time) in times.enumerated() {
                Thread.sleep(forTimeInterval: max(0, start + time - first - CACurrentMediaTime()))
                beat.came(surfaces[index % surfaces.count])
            }
        }
        feeder.qualityOfService = .userInteractive
        feeder.start()
        try await wait(until: start + times[times.count - 1] - first + 0.5)
        let count = beat.count
        let visible = window.occlusionState.contains(.visible)
        beat.close()
        window.close()
        guard visible else { throw ReplayFailure(description: "the window was covered, so the screen gave no beat") }
        let beats = Double(max(count.shown + count.repeated, 1))
        print(String(format: "%d pictures: %d shown, %.2f%% repeated, %.2f%% dropped, %.2f%% of the refreshes came late", times.count,
                     count.shown, Double(count.repeated) * 100 / beats, Double(count.dropped) * 100 / beats, Double(count.late) * 100 / beats))
        guard count.shown > times.count * 9 / 10 else { throw ReplayFailure(description: "only \(count.shown) pictures went through the queue") }
        print("PASS: replayed on this Mac's screen")
    }

    private func wait(until end: Double) async throws { try await Task.sleep(for: .seconds(max(0, end - CACurrentMediaTime()))) }

    private static func picture(_ grey: UInt8) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, 1080, 2340, kCVPixelFormatType_32BGRA, attributes, &made)
        guard let made else { throw ReplayFailure(description: "no memory for a picture") }
        CVPixelBufferLockBaseAddress(made, [])
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        guard let base = CVPixelBufferGetBaseAddress(made) else { throw ReplayFailure(description: "a picture without memory") }
        memset(base, Int32(grey), CVPixelBufferGetBytesPerRow(made) * CVPixelBufferGetHeight(made))
        return made
    }
}
