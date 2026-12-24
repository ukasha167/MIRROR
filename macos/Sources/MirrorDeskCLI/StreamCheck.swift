import CoreVideo
import Foundation
import MirrorDesk
import MirrorRenderer

/// The native decoder gets frames for 5 s, on a real phone. With a package, that app opens on the virtual display.
struct StreamCheck {
    let adb: AdbClient
    let server: ScrcpyServer
    let phone: PhoneEndpoint
    let mode: MirrorMode
    let package: String?

    func callAsFunction() async throws {
        let tasks = await OwnTasks(adb: adb, serial: phone.serial)
        if let package { try await tasks.requireClosed(package) }
        let config = NativeMirrorConfig(mode: mode, serverPath: server.path)
        let client = ScrcpyStreamClient()
        let (counter, log) = (FrameCounter(), LogBuffer())
        client.onPixelBuffer = { buffer, _ in
            counter.add(CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer)))
        }
        client.onStateChanged = { print("state: \($0)") }
        client.onServerLog = { log.append($0) }
        try await client.start(serial: phone.serial, adbPath: adb.adbPath, maxSize: config.maxSize,
                               maxFps: NativeMirrorConfig.maxFps, options: config.streamOptions)
        do {
            try await Task.sleep(for: .seconds(3))
            if let package { try await open(package, client, log, tasks) }
            try await Task.sleep(for: .seconds(2))
        } catch {
            await tasks.endAll()
            client.stop()
            throw error
        }
        await tasks.endAll()
        client.stop()
        let (frames, size) = counter.snapshot
        // A still screen sends few frames; any decoded frame proves the path works.
        guard frames > 0 else { throw CheckFailure("no frames decoded") }
        print("PASS: \(frames) frames at \(Int(size.width))x\(Int(size.height)) via \(phone.transport)")
    }

    private func open(_ package: String, _ client: ScrcpyStreamClient, _ log: LogBuffer, _ tasks: OwnTasks) async throws {
        guard let id = PhoneApps.virtualDisplayID(inServerLog: log.text) else {
            throw CheckFailure("no virtual display id in server log")
        }
        client.sendControl(ScrcpyControlEncoder.startApp(packageName: package))
        try await tasks.note(package, on: id)
        guard try await !tasks.left().isEmpty else { throw CheckFailure("\(package) not on display \(id)") }
        print("PASS: \(package) opened on virtual display \(id)")
    }
}

/// Counts decoded frames from a native session.
final class FrameCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var size = CGSize.zero
    func add(_ s: CGSize) { lock.withLock { count += 1; size = s } }
    var snapshot: (Int, CGSize) { lock.withLock { (count, size) } }
}
