import CoreImage
import CoreVideo
import Foundation
import MirrorDesk
import MirrorRenderer

/// Opens a virtual display, starts one activity on it and saves what the Mac decoded as a PNG.
/// The phone's own screen is never captured.
struct Snapshot {
    let adb: AdbClient
    let server: ScrcpyServer
    let phone: PhoneEndpoint
    /// `package/.Activity`, as `am start -n` takes it.
    let component: String
    let file: URL
    let size: (width: Int, height: Int, dpi: Int)
    /// Android's status bar and wallpaper, as in the desk window.
    let systemBars: Bool

    func callAsFunction() async throws {
        let parts = component.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, component.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._/$".contains($0)) }) else {
            throw CheckFailure("\(component) is not a component. Expected package/.Activity")
        }
        let config = NativeMirrorConfig(mode: .desk(width: size.width, height: size.height, dpi: size.dpi),
                                        serverPath: server.path, transport: phone.transport, soloApp: !systemBars)
        let tasks = await OwnTasks(adb: adb, serial: phone.serial)
        let package = String(parts[0])
        try await tasks.requireClosed(package)
        let client = ScrcpyStreamClient()
        let (last, log) = (LastPicture(), LogBuffer())
        client.onPixelBuffer = { picture, _ in last.set(picture) }
        client.onServerLog = { log.append($0) }
        try await client.start(serial: phone.serial, adbPath: adb.adbPath, maxSize: 0,
                               maxFps: NativeMirrorConfig.maxFps, options: config.streamOptions)
        do {
            try await take(last, log) { try await tasks.note(package, on: $0) }
        } catch {
            await tasks.endAll()
            client.stop()
            throw error
        }
        await tasks.endAll()
        client.stop()
    }

    private func take(_ last: LastPicture, _ log: LogBuffer, started note: (Int) async throws -> Void) async throws {
        try await Task.sleep(for: .seconds(1))
        guard let id = PhoneApps.virtualDisplayID(inServerLog: log.text) else {
            throw CheckFailure("no virtual display id in server log")
        }
        let started = try await ProcessCommandRunner().run(
            adb.adbPath, ["-s", phone.serial, "shell", "am", "start", "--display", "\(id)", "-n", "'\(component)'"])
        print((started.stdout + started.stderr).trimmingCharacters(in: .whitespacesAndNewlines))
        try await note(id)
        try await Task.sleep(for: .seconds(5))
        guard let picture = last.picture else { throw CheckFailure("no picture from the phone") }
        try CIContext().writePNGRepresentation(of: CIImage(cvPixelBuffer: picture), to: file, format: .RGBA8,
                                               colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB())
        print("PASS: \(component) on display \(id), saved to \(file.path)")
    }
}

private final class LastPicture: @unchecked Sendable {
    private let lock = NSLock()
    private var newest: CVPixelBuffer?
    func set(_ picture: CVPixelBuffer) { lock.withLock { newest = picture } }
    var picture: CVPixelBuffer? { lock.withLock { newest } }
}
