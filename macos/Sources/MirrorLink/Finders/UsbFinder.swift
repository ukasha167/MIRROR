import Foundation

/// The paired phone on the cable. It starts the helper when none runs, so the cable always works.
///
/// `watch` follows adb's list. The adb server sends a new list at each change, so nothing polls.
public actor UsbFinder: LinkFinder, LinkTrigger {
    private struct Forward {
        let helperPort: UInt16
        let localPort: UInt16
    }

    public nonisolated let kind = LinkPath.Kind.usb
    private static let longestPause = Duration.seconds(60)

    private let adb: any AdbBridge
    private let pairing: UsbPairing
    private let clock: any LinkClock
    private var attached: Set<String> = []
    private var forwards: [String: Forward] = [:]

    public init(adb: any AdbBridge, files: HelperFiles, clock: any LinkClock = SystemLinkClock()) {
        self.adb = adb
        pairing = UsbPairing(adb: adb, files: files)
        self.clock = clock
    }

    public nonisolated func paths(for phone: PairedPhone) -> AsyncThrowingStream<LinkPath, any Error> {
        AsyncThrowingStream { feed in
            let task = Task {
                do {
                    if let path = try await path(to: phone) { feed.yield(path) }
                    feed.finish()
                } catch {
                    feed.finish(throwing: error)
                }
            }
            feed.onTermination = { _ in task.cancel() }
        }
    }

    public func watch(_ changed: @escaping @Sendable () async -> Void) async {
        var pause = Duration.seconds(1)
        while !Task.isCancelled {
            do {
                for try await list in adb.phones() {
                    pause = .seconds(1)
                    if update(list) { await changed() }
                }
            } catch {
                // The adb server ended or did not start. Android Studio restarts it at times.
            }
            attached = []
            if Task.isCancelled { break }
            forwards = [:]
            try? await clock.sleep(for: pause)
            pause = min(pause * 2, Self.longestPause)
        }
        // In a task of its own, because this one is cancelled and adb's answers would be too.
        await Task { await removeForwards() }.value
    }

    private func removeForwards() async {
        let old = forwards
        forwards = [:]
        for (serial, forward) in old { try? await adb.removeForward(forward.localPort, serial: serial) }
    }

    /// True when a phone was attached that was not there before.
    private func update(_ list: [AttachedPhone]) -> Bool {
        let now = Set(list.filter(\.isUsable).map(\.serial))
        let new = now.subtracting(attached)
        attached = now
        // adb removes the forwards of a phone that left.
        forwards = forwards.filter { now.contains($0.key) }
        return !new.isEmpty
    }

    private func path(to phone: PairedPhone) async throws -> LinkPath? {
        guard attached.contains(phone.serial) else { return nil }
        let port = try await pairing.ensureHelper(for: phone)
        if let known = forwards[phone.serial], known.helperPort == port { return usbPath(known) }
        // Not part of a search that can be cancelled: a forward that nobody noted would stay behind.
        let forward = try await Task { [adb] in
            Forward(helperPort: port, localPort: try await adb.forward(to: port, serial: phone.serial))
        }.value
        if attached.contains(phone.serial) { forwards[phone.serial] = forward }
        return usbPath(forward)
    }

    private nonisolated func usbPath(_ forward: Forward) -> LinkPath? {
        LinkPath(kind, host: "127.0.0.1", port: forward.localPort, helperPort: forward.helperPort)
    }
}
