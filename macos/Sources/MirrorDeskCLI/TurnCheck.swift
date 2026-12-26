import CoreVideo
import Foundation
import MirrorDesk
import MirrorLink

/// The phone-shaped window on a real phone that stays locked: turns the session's own display on its side and back,
/// as an app in landscape does, and compares the window's shape and the pictures. The window stays off the screen.
/// Opens no app and touches nothing. Needs the cable. Takes about 15 s.
@MainActor
struct TurnCheck {
    let adb: AdbClient
    let server: ScrcpyServer

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server)
        do {
            try await run(temporary)
        } catch {
            try? await Task.sleep(for: .seconds(1))
            try? await temporary.remove()
            throw error
        }
        try await Task.sleep(for: .seconds(1))
        try await temporary.remove()
        try await Task.sleep(for: .seconds(1))
        let left = try await PhoneTraces(adb: adb, serial: temporary.phone.serial).leftovers()
        guard left.isEmpty else { throw CheckFailure("left behind: \(left.joined(separator: ", "))") }
        print("PASS: the window turned with the display and back, and nothing is left behind")
    }

    private func run(_ temporary: TemporaryLink) async throws {
        guard let screen = await temporary.screen() else { throw CheckFailure("the phone did not tell the size of its screen") }
        let window = MirrorWindowController(
            phone: temporary.phone, adbPath: adb.adbPath, serverPath: server.path, mode: .defaultDesk, phoneShape: true,
            phoneSize: screen, session: LinkWindowSession(link: temporary.link))
        window.onStatus = { print("note: \($0)") }
        defer { window.close() }
        window.phoneLearned(PhoneLook(), dpi: await temporary.dpi())
        window.startHidden()
        try await expect(window, "upright", isWide: false)
        guard let display = window.shownDisplay else { throw CheckFailure("the phone named no display") }
        do {
            for (name, turn) in [("on its side", 1), ("upright again", 0), ("on the other side", 3), ("upright at the end", 0)] {
                try await rotate(temporary.phone, display, "lock", "\(turn)")
                try await expect(window, name, isWide: turn != 0)
            }
        } catch {
            try? await free(temporary.phone, display)
            throw error
        }
        try await free(temporary.phone, display)
    }

    /// Android keeps a display's rotation for the next one with the same name, so it ends upright.
    private func free(_ phone: PhoneEndpoint, _ display: Int) async throws {
        try await rotate(phone, display, "lock", "0")
        try await rotate(phone, display, "free")
    }

    private func rotate(_ phone: PhoneEndpoint, _ display: Int, _ words: String...) async throws {
        // Display 0 is the phone's own screen.
        guard display > 0 else { throw CheckFailure("display \(display) is not a session's") }
        let result = try await ProcessCommandRunner().run(
            adb.adbPath, ["-s", phone.serial, "shell", "wm", "user-rotation", "-d", "\(display)"] + words)
        guard !result.stdout.contains("rror") else { throw CheckFailure("wm user-rotation: \(result.stdout)") }
    }

    private func expect(_ window: MirrorWindowController, _ name: String, isWide: Bool) async throws {
        let start = ContinuousClock.now
        func isWideNow(_ size: CGSize) -> Bool { size.width > size.height }
        while true {
            let picture = window.picture.map { CGSize(width: CVPixelBufferGetWidth($0), height: CVPixelBufferGetHeight($0)) }
            if window.isLive, let picture, let wanted = window.wantedDisplay, isWideNow(picture) == isWide, isWideNow(window.shownSize) == isWide,
               abs(picture.width - CGFloat(wanted.width)) <= 16, abs(picture.height - CGFloat(wanted.height)) <= 16 {
                print("ok: \(name): \(Int(picture.width)) x \(Int(picture.height)) after \(Int((.now - start) / .milliseconds(1))) ms")
                return try await Task.sleep(for: .milliseconds(500))
            }
            guard ContinuousClock.now - start < .seconds(10) else {
                throw CheckFailure("\(name): the picture is \(picture.map { "\($0)" } ?? "missing"), the window \(window.shownSize)")
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}
