import CoreImage
import CoreVideo
import Foundation
import MirrorDesk
import MirrorLink

/// The phone-shaped window on a real phone that stays locked: opens it, drags it to a tablet's and a desktop's
/// width, makes it smaller with Cmd-minus and gives it the phone's shape again. After each step it compares
/// the picture's size, and the width and density that Android gives to Mirror Home. The window stays off the
/// screen. Touches nothing and opens no app. Needs the cable. Takes about 15 s.
///
/// The pictures in `folder` show the apps of the phone's owner. Do not share them.
@MainActor
struct ResizeCheck {
    let adb: AdbClient
    let server: ScrcpyServer
    let folder: URL?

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
        print("PASS: each size reached the phone, its apps got the layout for it, and nothing is left behind")
    }

    private func run(_ temporary: TemporaryLink) async throws {
        guard let screen = await temporary.screen() else { throw CheckFailure("the phone did not tell the size of its screen") }
        let own = AppLayout(onDisplay: 0, in: try await dump(temporary.phone))
        guard own?.width == Int(screen.width) else { throw CheckFailure("the helper says \(Int(screen.width)) dp, Android \(own?.width ?? 0) dp") }
        print("ok: the phone's screen is \(Int(screen.width)) x \(Int(screen.height)) dp")
        let window = MirrorWindowController(
            phone: temporary.phone, adbPath: adb.adbPath, serverPath: server.path, mode: .defaultDesk, phoneShape: true,
            phoneSize: screen, session: LinkWindowSession(link: temporary.link))
        window.onStatus = { print("note: \($0)") }
        defer { window.close() }
        window.phoneLearned(PhoneLook(), dpi: await temporary.dpi())

        let start = ContinuousClock.now
        window.startHidden()
        try await expect(window, temporary.phone, "phone", from: start, width: Int(screen.width))
        try await step(window, temporary.phone, "tablet", width: 700) { $0.drag(toDp: 700) }
        try await step(window, temporary.phone, "desktop", width: 1000) { $0.drag(toDp: 1000) }
        try await step(window, temporary.phone, "phone-again", width: Int(screen.width)) { $0.pressPhoneSize() }
        try await step(window, temporary.phone, "smaller", width: Int(screen.width)) { $0.pressSmaller() }
    }

    private func step(_ window: MirrorWindowController, _ phone: PhoneEndpoint, _ name: String, width: Int, _ change: (MirrorWindowController) -> Void) async throws {
        let start = ContinuousClock.now
        change(window)
        try await expect(window, phone, name, from: start, width: width)
    }

    /// Waits for the picture in the size that the window asked for, then for Android's word about it.
    private func expect(_ window: MirrorWindowController, _ phone: PhoneEndpoint, _ name: String, from start: ContinuousClock.Instant, width: Int) async throws {
        guard let wanted = window.wantedDisplay else { return }
        let size = CGSize(width: Int(wanted.width), height: Int(wanted.height))
        while !(window.isLive && window.shownDisplay != nil && window.pictureSize == size) {
            guard ContinuousClock.now - start < .seconds(10) else {
                throw CheckFailure("\(name): the picture is \(window.pictureSize), expected \(size)")
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        let time = Int((.now - start) / .milliseconds(1))
        guard let display = window.shownDisplay else { return }
        var seen: AppLayout?
        func fits(_ layout: AppLayout) -> Bool { abs(layout.width - width) <= 1 + width / 200 && layout.dpi == Int(wanted.dpi) }
        for _ in 0..<30 {
            let dump = try await dump(phone)
            if PhoneApps.front(onDisplay: display, in: dump) == HomeCheck.home { seen = AppLayout(onDisplay: display, in: dump) }
            if let seen, fits(seen) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard let seen, fits(seen) else {
            throw CheckFailure("\(name): Mirror Home has \(seen.map { "\($0.width) dp at \($0.dpi) dpi" } ?? "no layout"), expected \(width) dp at \(wanted.dpi) dpi")
        }
        print("ok: \(name): \(wanted.width) x \(wanted.height) after \(time) ms, \(seen.width) dp wide at \(seen.dpi) dpi")
        try await Task.sleep(for: .milliseconds(700))
        try save(window, name)
    }

    private func dump(_ phone: PhoneEndpoint) async throws -> String {
        try await ProcessCommandRunner().run(adb.adbPath, ["-s", phone.serial, "shell", "dumpsys", "activity", "activities"]).stdout
    }

    private func save(_ window: MirrorWindowController, _ name: String) throws {
        guard let folder else { return }
        guard let picture = window.picture else { throw CheckFailure("no picture from the phone for \(name)") }
        try CIContext().writePNGRepresentation(
            of: CIImage(cvPixelBuffer: picture), to: folder.appendingPathComponent("\(name).png"), format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB())
    }
}

/// What Android tells the app in front on a display about its room.
struct AppLayout: Equatable {
    /// In dp.
    let width: Int
    let dpi: Int

    /// From `dumpsys activity activities`. Each display has a block with its tasks, and the configuration of Mirror
    /// Home is a line after its `ActivityRecord`. The corner for drags, a small task, comes before it. The line is
    /// `CurrentConfiguration={1.15 410mcc1mnc [en_US] ldltr sw411dp w411dp h891dp 420dpi nrm long`.
    init?(onDisplay display: Int, in dump: String) {
        guard let block = dump.components(separatedBy: "Display #").first(where: { $0.hasPrefix("\(display) ") }) else { return nil }
        let lines = block.split(separator: "\n")
        // The phone's own screen does not show Mirror Home. There the first task counts.
        let home = lines.firstIndex { $0.contains("Hist ") && $0.contains(HomeCheck.home) } ?? 0
        guard let line = lines[home...].first(where: { $0.contains("CurrentConfiguration={") }),
              let found = line.firstMatch(of: /\ w(\d+)dp h\d+dp (\d+)dpi/), let width = Int(found.1), let dpi = Int(found.2) else { return nil }
        (self.width, self.dpi) = (width, dpi)
    }
}
