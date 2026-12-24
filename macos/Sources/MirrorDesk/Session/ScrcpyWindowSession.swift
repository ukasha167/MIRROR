import CoreVideo
import Foundation
import MirrorLink
import MirrorRenderer

/// A window's session over adb: one scrcpy-server for each start.
public final class ScrcpyWindowSession: WindowSession, @unchecked Sendable {
    public let followsPhone = false
    public var onPicture: (@Sendable (CVPixelBuffer) -> Void)? {
        didSet {
            let onPicture = onPicture
            client.onPixelBuffer = { picture, _ in onPicture?(picture) }
        }
    }
    public var onEvent: (@Sendable (WindowSessionEvent) -> Void)? {
        didSet {
            let onEvent = onEvent
            client.onVideoDimensionsChanged = { onEvent?(.size($0)) }
            client.onStateChanged = { state in
                switch state {
                case .streaming: onEvent?(.live)
                case .failed(let message): onEvent?(.ended(String(message.split(separator: "\n").last ?? "")))
                case .idle, .starting: break
                }
            }
        }
    }

    private let adbPath: String
    private let client = ScrcpyStreamClient()

    public init(adbPath: String) { self.adbPath = adbPath }

    public func start(_ config: NativeMirrorConfig, on phone: PhoneEndpoint, app: String?) async throws {
        if config.mode != .panelOff {
            let log = LogScanner()
            client.onServerLog = { [onEvent] chunk in
                if let id = log.virtualDisplayID(after: chunk) { onEvent?(.display(id)) }
            }
        }
        try await client.start(serial: phone.serial, adbPath: adbPath, maxSize: config.maxSize,
                               maxFps: NativeMirrorConfig.maxFps, initialPackage: app, options: config.streamOptions)
    }

    public func stop() { client.stop() }

    public func sendControl(_ message: Data) { client.sendControl(message) }

    public func resize(_ size: ResizeDisplay) {
        client.sendControl(ScrcpyControlEncoder.resizeDisplay(width: Int(size.width), height: Int(size.height), dpi: Int(size.dpi)))
    }
}

/// Collects server output until the virtual display id shows up.
final class LogScanner: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    private var found = false

    func virtualDisplayID(after chunk: String) -> Int? {
        lock.withLock {
            guard !found else { return nil }
            text += chunk
            guard let id = PhoneApps.virtualDisplayID(inServerLog: text) else { return nil }
            found = true
            text = ""
            return id
        }
    }
}
