import CoreMedia
import CoreVideo
import Foundation
import MirrorDesk
import MirrorRenderer

/// Measures the time from sending a touch to decoding the first frame it changed (spike S7 in
/// PLAN.md). It opens Calculator on a phone-size virtual display and presses the "5" key 40
/// times. The app's own reaction time is included. The Mac's drawing and screen refresh come on top. Takes about 50 s per run.
struct LatencyCheck {
    let adb: AdbClient
    let server: ScrcpyServer
    let phone: PhoneEndpoint

    private let presses = 40
    private let app = "com.google.android.calculator"

    func callAsFunction() async throws {
        let config = NativeMirrorConfig(mode: .desk(width: 1080, height: 2340, dpi: 420), serverPath: server.path,
                                        transport: phone.transport, soloApp: true)
        let client = ScrcpyStreamClient()
        let watch = ChangeWatch()
        client.onPixelBuffer = { buffer, _ in watch.add(buffer, at: .now) }
        try await client.start(serial: phone.serial, adbPath: adb.adbPath, maxSize: config.maxSize,
                               maxFps: NativeMirrorConfig.maxFps, options: config.streamOptions)
        defer { client.stop() }
        client.sendControl(ScrcpyControlEncoder.startApp(packageName: app))
        try await Task.sleep(for: .seconds(4))

        let size = watch.size
        guard let width = UInt16(exactly: size.width), let height = UInt16(exactly: size.height), width > 0, height > 0 else {
            fail("no picture from the phone, or its size \(size) is out of range")
        }
        func touch(_ action: ScrcpyControlEncoder.TouchAction) {
            client.sendControl(ScrcpyControlEncoder.injectTouch(
                action: action, pointerId: 0, x: Int32(width) * 37 / 100, y: Int32(height) * 3 / 4,
                screenWidth: width, screenHeight: height, pressure: action == .up ? 0 : 1, actionButton: 0, buttons: 0))
        }

        var times: [Double] = []
        var missed = 0
        for _ in 0..<presses {
            // Uneven gaps, so presses do not line up with the phone's refresh.
            try await Task.sleep(for: .milliseconds(Int.random(in: 700...900)))
            let sent = ContinuousClock.now
            watch.arm()
            touch(.down)
            try await Task.sleep(for: .milliseconds(60))
            touch(.up)
            try await Task.sleep(for: .milliseconds(340))
            if let seen = watch.firstChange { times.append((seen - sent) / .milliseconds(1)) } else { missed += 1 }
        }
        guard times.count >= presses * 9 / 10 else { fail("\(missed) of \(presses) presses changed nothing on screen") }
        times.sort()
        func at(_ share: Double) -> String { String(format: "%.0f", times[Int(Double(times.count - 1) * share)]) }
        print("PASS: touch to decoded frame via \(phone.transport), ms: fastest \(at(0)), median \(at(0.5)), "
            + "90th percentile \(at(0.9)), slowest \(at(1)); \(times.count) presses, \(missed) without a change")
    }
}

/// Notes when the first frame arrives in which the pressed key looks different. It compares one
/// brightness sample in every 8 x 8 pixels around the key. The key's highlight fades in over
/// several frames, so one changed sample counts. The blinking cursor is outside this area.
private final class ChangeWatch: @unchecked Sendable {
    private static let step = 8
    /// The area around the "5" key, as shares of the picture's width and height.
    private static let area = (x: 0.26...0.48, y: 0.71...0.80)

    private let lock = NSLock()
    private var last: [UInt8] = []
    private var armed = false
    private var seen: ContinuousClock.Instant?
    private var frameSize = CGSize.zero

    var size: CGSize { lock.withLock { frameSize } }
    var firstChange: ContinuousClock.Instant? { lock.withLock { seen } }

    func arm() {
        lock.withLock {
            armed = true
            seen = nil
        }
    }

    func add(_ buffer: CVPixelBuffer, at time: ContinuousClock.Instant) {
        let samples = Self.samples(buffer)
        lock.withLock {
            frameSize = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
            defer { last = samples }
            guard armed, samples.count == last.count else { return }
            if zip(samples, last).contains(where: { abs(Int($0) - Int($1)) > 3 }) {
                seen = time
                armed = false
            }
        }
    }

    private static func pixels(_ share: ClosedRange<Double>, of length: Int) -> StrideTo<Int> {
        stride(from: Int(Double(length) * share.lowerBound), to: Int(Double(length) * share.upperBound), by: step)
    }

    private static func samples(_ buffer: CVPixelBuffer) -> [UInt8] {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return [] }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let planar = CVPixelBufferIsPlanar(buffer)
        guard let base = planar ? CVPixelBufferGetBaseAddressOfPlane(buffer, 0) : CVPixelBufferGetBaseAddress(buffer) else {
            return []
        }
        let row = planar ? CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) : CVPixelBufferGetBytesPerRow(buffer)
        // Planar frames start with one brightness byte per pixel, the others hold BGRA.
        let pixel = planar ? 1 : 4
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        var out: [UInt8] = []
        for y in pixels(area.y, of: CVPixelBufferGetHeight(buffer)) {
            for x in pixels(area.x, of: CVPixelBufferGetWidth(buffer)) {
                out.append(bytes[y * row + x * pixel + (planar ? 0 : 1)])
            }
        }
        return out
    }
}
