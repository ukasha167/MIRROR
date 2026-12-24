import CoreVideo
import Foundation
import MirrorDesk
import MirrorRenderer

/// Google's Calculator on a phone-size virtual display, as something to press and look at.
struct Calculator {
    static let package = "com.google.android.calculator"
    static let mode = MirrorMode.desk(width: 1080, height: 2340, dpi: 420)
    /// The "5" key, as percent of the picture's width and height.
    static let key = (x: 37, y: 75)

    let session: any WindowSession
    let front: FrontApp
    /// Whoever opens this Calculator ends it with `endAll`, before the session stops.
    let tasks: OwnTasks
    let watch = ChangeWatch()
    private let display = LastDisplay()

    init(session: any WindowSession, adb: AdbClient, serial: String, tasks: OwnTasks) {
        (self.session, self.tasks) = (session, tasks)
        front = FrontApp(adb: adb, serial: serial)
    }

    /// Set `session.onEvent` before this. Returns when the app had time to open. Throws and starts nothing
    /// when the phone's owner has a Calculator open.
    func open(on phone: PhoneEndpoint, serverPath: String) async throws {
        let config = NativeMirrorConfig(mode: Self.mode, serverPath: serverPath, transport: phone.transport, soloApp: true)
        session.onPicture = { [watch] in watch.add($0, at: .now) }
        let onEvent = session.onEvent
        session.onEvent = { [display] event in
            if case .display(let id) = event { display.id = id }
            onEvent?(event)
        }
        try await tasks.requireClosed(Self.package)
        try await session.start(config, on: phone, app: Self.package)
        try await Task.sleep(for: .seconds(4))
        if let id = display.id { try await tasks.note(Self.package, on: id) }
        guard size != nil else { throw CheckFailure("no picture from the phone, or its size \(watch.size) is out of range") }
    }

    private var size: (width: UInt16, height: UInt16)? {
        guard let width = UInt16(exactly: watch.size.width), let height = UInt16(exactly: watch.size.height),
              width > 0, height > 0 else { return nil }
        return (width, height)
    }

    /// Presses "5" and returns the time until a frame in which it looks different. Takes 500 ms.
    /// Throws and presses nothing when another app is in front.
    func press() async throws -> Duration? {
        try await front.require(Self.package, on: display.id)
        let sent = ContinuousClock.now
        watch.arm()
        touch(.down)
        try await Task.sleep(for: .milliseconds(60))
        touch(.up)
        try await Task.sleep(for: .milliseconds(340))
        return watch.firstChange.map { $0 - sent }
    }

    private func touch(_ action: ScrcpyControlEncoder.TouchAction) {
        guard let (width, height) = size else { return }
        session.sendControl(ScrcpyControlEncoder.injectTouch(
            action: action, pointerId: 0, x: Int32(width) * Int32(Self.key.x) / 100, y: Int32(height) * Int32(Self.key.y) / 100,
            screenWidth: width, screenHeight: height, pressure: action == .up ? 0 : 1, actionButton: 0, buttons: 0))
    }
}

private final class LastDisplay: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int?
    var id: Int? {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

struct CheckFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Notes when the first frame arrives in which the pressed key looks different. It compares one
/// brightness sample in every 8 x 8 pixels around the key. The key's highlight fades in over
/// several frames, so one changed sample counts. The blinking cursor is outside this area.
final class ChangeWatch: @unchecked Sendable {
    private static let step = 8
    /// The area around the "5" key, as shares of the picture's width and height.
    private static let area = (x: 0.26...0.48, y: 0.71...0.80)

    private let lock = NSLock()
    private var last: [UInt8] = []
    private var armed = false
    private var seen: ContinuousClock.Instant?
    private var frameSize = CGSize.zero
    private var arrivals: [ContinuousClock.Instant] = []

    var size: CGSize { lock.withLock { frameSize } }
    /// When each frame was decoded.
    var times: [ContinuousClock.Instant] { lock.withLock { arrivals } }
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
            arrivals.append(time)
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
