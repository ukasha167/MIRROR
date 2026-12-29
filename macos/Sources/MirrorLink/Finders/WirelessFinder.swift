import Foundation

/// The paired phone in adb's list without a cable, through Android's Wireless debugging. It starts the helper there,
/// so a phone that was restarted needs no cable in a Wi-Fi that its owner approved.
///
/// adb connects by itself to a phone with Wireless debugging on that knows this Mac's key. Only the start goes through
/// adb. The link then uses the phone's own address.
public actor WirelessFinder: LinkFinder, LinkTrigger {
    public nonisolated let kind = LinkPath.Kind.wireless
    private static let longestPause = Duration.seconds(60)

    private let adb: any AdbBridge
    private let pairing: UsbPairing
    private let clock: any LinkClock
    /// adb's names for phones without a cable. The same phone can have two.
    private var attached: [String] = []
    /// A search that replaces another one waits for the same start.
    private var starts: [PairedPhone: Task<LinkPath?, any Error>] = [:]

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
                    let now = list.filter { !$0.isOnCable && $0.state == "device" }.map(\.serial)
                    let isNew = !Set(now).subtracting(attached).isEmpty
                    attached = now
                    if isNew { await changed() }
                }
            } catch {
                // The adb server ended or did not start.
            }
            attached = []
            if Task.isCancelled { break }
            try? await clock.sleep(for: pause)
            pause = min(pause * 2, Self.longestPause)
        }
        await Task { await endStarts() }.value
    }

    /// Before the helper is replaced or deleted: a start that is still running would bring it back.
    public func endStarts() async {
        let old = starts.values
        starts = [:]
        for start in old { start.cancel() }
        for start in old { _ = await start.result }
    }

    private func path(to phone: PairedPhone) async throws -> LinkPath? {
        guard !attached.isEmpty else { return nil }
        // What the link learns meanwhile must not start the helper twice.
        let key = PairedPhone(serial: phone.serial, model: "", certificate: phone.certificate, port: 1)
        let start = starts[key] ?? Task { [attached] in try await self.start(phone, attached) }
        starts[key] = start
        defer { if starts[key] == start { starts[key] = nil } }
        return try await start.value
    }

    private func start(_ phone: PairedPhone, _ attached: [String]) async throws -> LinkPath? {
        for name in attached {
            guard try await AdbWireless.serial(of: name, adb) == phone.serial else { continue }
            let port = try await pairing.ensureHelper(for: phone, at: name)
            let addresses = try await adb.run("ip -f inet addr show", serial: name)
            guard let host = PhoneAddress.parse(addresses) else { return nil }
            return LinkPath(kind, host: host, port: port, helperPort: port)
        }
        return nil
    }
}

/// adb's names for phones without a cable.
enum AdbWireless {
    /// The serial that the same phone has on the cable. Nil when the phone does not tell.
    ///
    /// The name is `adb-SER1-AbCdEf._adb-tls-connect._tcp` or `192.168.1.230:37155`. A serial can hold a dash and the
    /// second form holds none, so this asks the phone.
    static func serial(of name: String, _ adb: any AdbBridge) async throws -> String? {
        let answer = try await adb.run("getprop ro.serialno", serial: name).trimmingCharacters(in: .whitespacesAndNewlines)
        return answer.isEmpty ? nil : answer
    }
}
