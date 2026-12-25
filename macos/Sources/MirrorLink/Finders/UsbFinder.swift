import Foundation

/// The paired phone on the cable. It starts the helper when none runs, so the cable always works.
///
/// `watch` follows adb's list. The adb server sends a new list at each change, so nothing polls.
public actor UsbFinder: LinkFinder, LinkTrigger {
    private struct Forward {
        let helperPort: UInt16
        let localPort: UInt16
    }

    /// With the certificate, so that a phone that was paired again does not get the answer for its old pairing.
    private struct Start: Hashable {
        let serial: String
        let certificate: Data
    }

    public nonisolated let kind = LinkPath.Kind.usb
    private static let longestPause = Duration.seconds(60)

    private let adb: any AdbBridge
    private let pairing: UsbPairing
    private let clock: any LinkClock
    private var attached: Set<String> = []
    private var forwards: [String: Forward] = [:]
    /// Installing and starting the helper takes about 5 s, longer than some searches live: "Try Again" and each
    /// change of the network replace the search. The next one waits for the same start.
    private var starts: [Start: Task<Forward, any Error>] = [:]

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
        await Task {
            await endStarts()
            await removeForwards()
        }.value
    }

    /// Before the helper is replaced or deleted: a start that is still running would bring it back.
    public func endStarts() async {
        let old = starts.values
        starts = [:]
        for start in old { start.cancel() }
        for start in old { _ = await start.result }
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
        for (key, start) in starts where !now.contains(key.serial) {
            start.cancel()
            starts[key] = nil
        }
        return !new.isEmpty
    }

    private func path(to phone: PairedPhone) async throws -> LinkPath? {
        guard attached.contains(phone.serial) else { return nil }
        let key = Start(serial: phone.serial, certificate: phone.certificate)
        let start = starts[key] ?? Task { try await self.start(phone) }
        starts[key] = start
        defer { if starts[key] == start { starts[key] = nil } }
        return usbPath(try await start.value)
    }

    private func start(_ phone: PairedPhone) async throws -> Forward {
        let port = try await pairing.ensureHelper(for: phone)
        if let known = forwards[phone.serial], known.helperPort == port { return known }
        // Not part of a start that can be cancelled: a forward that nobody noted would stay behind.
        let forward = try await Task { [adb] in
            Forward(helperPort: port, localPort: try await adb.forward(to: port, serial: phone.serial))
        }.value
        if attached.contains(phone.serial) { forwards[phone.serial] = forward }
        return forward
    }

    private nonisolated func usbPath(_ forward: Forward) -> LinkPath? {
        LinkPath(kind, host: "127.0.0.1", port: forward.localPort, helperPort: forward.helperPort)
    }
}
