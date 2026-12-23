import AppKit
import MirrorRenderer

/// Finds and removes what a session that ended badly left on the Mac and the phone.
extension AdbClient {
    /// Removes the adb forwards Mirror made, on every phone. Leaves other programs' alone.
    public func removeOwnForwards() async {
        guard let list = try? await adb(["forward", "--list"]) else { return }
        for own in list.split(whereSeparator: \.isNewline).compactMap(ServerSession.ownForward) {
            try? await removeForward(serial: own.serial, localPort: own.port)
        }
    }

    /// Deletes server files that never started. Call it only before this app starts a session.
    func removeOwnServerFiles(serial: String) async {
        _ = try? await adb(["-s", serial, "shell", "rm", "-f"] + ServerSession.remoteFilePatterns)
    }

    /// `removeOwnForwards` for the moment before the process exits, when nothing async would
    /// finish. Gives up after `seconds`, so a stuck adb cannot stop the Mac from logging out.
    func removeOwnForwardsNow(seconds: Double = 2) {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await removeOwnForwards()
            done.signal()
        }
        _ = done.wait(timeout: .now() + seconds)
    }
}

/// Runs `action` once on every kind of quit the app can see: the menu, a quit event, logout,
/// `kill` and Ctrl-C. A crash or `kill -9` is handled at the next launch.
@MainActor
final class QuitWatcher {
    private var action: (@MainActor () -> Void)?
    private var observer: (any NSObjectProtocol)?
    private var signals: [any DispatchSourceSignal] = []

    init(center: NotificationCenter = .default, action: @escaping @MainActor () -> Void) {
        self.action = action
        observer = center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { [weak self] _ in
            // AppKit posts this on the main thread.
            MainActor.assumeIsolated { self?.quit() }
        }
        for number in [SIGTERM, SIGINT, SIGHUP] {
            // An empty handler, not SIG_IGN: child processes inherit SIG_IGN, and then
            // `Process.terminate` could no longer stop adb.
            signal(number) { _ in }
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApplication.shared.terminate(nil) } }
            source.resume()
            signals.append(source)
        }
    }

    private func quit() {
        action?()
        action = nil
    }
}
