import Foundation
import MirrorDesk

/// Puts the phone's pairing aside while a check uses a `TemporaryLink`, which needs one of its own. So the owner's
/// Mirror does not have to pair again. The copy stays on the phone, in a folder that only adb can read. A
/// check that was killed left it there, and the next one puts it back.
struct KeptPairing {
    private static let folder = "/data/local/tmp/mirror-helper"
    private static let program = "CLASSPATH=\(folder)/helper.jar app_process / dev.mirror.helper.Main"

    static let keep = "[ -e \(folder).kept ] || [ ! -f \(folder)/mac.crt ] || cp -Rp \(folder) \(folder).kept"
    /// The helper of the check may still run when the check failed.
    static let putBack = """
        [ -d \(folder).kept ] || exit 0; [ ! -f \(folder)/helper.jar ] || \(program) stop >/dev/null; \
        rm -rf \(folder); mv \(folder).kept \(folder) && \(program) start | grep -q '"running":true'
        """

    static let isLocked = "dumpsys window | grep -q isKeyguardShowing=true"

    let adb: AdbClient

    /// Runs `check`, and exits with its problem after the pairing is back. `locked` is false for a check that shows
    /// nothing and needs the clipboard, which Android closes with the lock, and nil for one that does not care.
    func around(locked: Bool? = true, _ check: () async throws -> Void) async {
        var problem: String?
        var serial: String?
        do {
            guard Self.isOnlyCheck() else { throw CheckFailure("another check runs. Two of them replace each other's pairing, so nothing ran.") }
            guard let phone = try await adb.devices().first(where: { $0.transport == .usb && $0.isReady }) else {
                throw CheckFailure("no phone on the cable")
            }
            // The apps of a check would come up under the owner's fingers.
            if let locked, try await run(Self.isLocked, phone.serial) != locked {
                throw CheckFailure(locked ? "the phone is unlocked, so nothing ran. Lock it and run this again." : "the phone is locked, so nothing ran. Unlock it and run this again.")
            }
            serial = phone.serial
            guard try await run(Self.keep, phone.serial) else { throw CheckFailure("could not put the pairing aside, so nothing ran") }
            try await check()
        } catch {
            problem = describe(error)
        }
        if let serial, (try? await run(Self.putBack, serial)) != true {
            print("note: the pairing is not back. Open Mirror with the cable in and choose Pair This Phone.")
        }
        if let problem { fail(problem) }
    }

    /// The lock ends with this process, however it ends.
    private static func isOnlyCheck() -> Bool {
        let file = open(NSTemporaryDirectory() + "mirror-desk-check.lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        return file >= 0 && flock(file, LOCK_EX | LOCK_NB) == 0
    }

    private func run(_ script: String, _ serial: String) async throws -> Bool {
        try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell", script]).exitCode == 0
    }
}
