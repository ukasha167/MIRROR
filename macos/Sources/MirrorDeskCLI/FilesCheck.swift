import CryptoKit
import Foundation
import MirrorDesk
import MirrorLink

/// Sends a large file and a folder over the new link to a real phone. The folder's connection breaks three times.
/// Compares the speed with adb's and the SHA-256 of every file, and deletes what it made.
struct FilesCheck {
    struct Size {
        var film = 200 << 20
        var files = 300
        var bytesPerFile = 40 << 10
        static let wifi = Size(film: 32 << 20, files: 100)
        /// The gate of milestone M4: 5 GB in 10,000 files.
        static let gate = Size(film: 200 << 20, files: 10_000, bytesPerFile: 500_000)
    }

    let adb: AdbClient
    let server: ScrcpyServer
    let isWifi: Bool
    let size: Size
    private let name = "mirror-check-\(UInt32.random(in: 0..<UInt32.max))"

    func callAsFunction() async throws {
        let mac = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { try? FileManager.default.removeItem(at: mac) }
        let folder = mac.appendingPathComponent(name)
        let film = mac.appendingPathComponent("\(name).bin")
        let sums = try make(folder, film)
        print("ok: made \(sums.count) files, \((size.files * size.bytesPerFile) >> 20) MiB")

        let temporary = try await TemporaryLink.open(adb: adb, server: server)
        do {
            try await run(temporary, folder, film, sums)
        } catch {
            try? await clean(temporary)
            try? await temporary.remove()
            throw error
        }
        try await clean(temporary)
        try await temporary.remove()
        print("PASS: every hash is equal, and nothing is left on the phone")
    }

    private func run(_ temporary: TemporaryLink, _ folder: URL, _ film: URL, _ sums: [String: String]) async throws {
        let serial = temporary.phone.serial
        // For the comparison only.
        let rival = isWifi ? try await adb.devices().first { $0.transport == .wifi && $0.isReady }?.serial : serial
        let link: any FileLink = isWifi ? WifiOnly(link: temporary.link) : temporary.link

        // adb first and last, so that a phone that gets warm counts for both.
        let adbBefore = try await push(film, rival)
        let start = ContinuousClock.now
        let outcome = try await FileTransfer(over: link).send(film)
        let rate = megabytes(since: start)
        let adbAfter = try await push(film, rival)
        print("ok: \(outcome.savedName) at \(text(rate)) MB/s")
        if let adbBefore, let adbAfter {
            print("ok: adb push over the same path: \(text(adbBefore)) and \(text(adbAfter)) MB/s. That is \(Int(rate / (adbBefore + adbAfter) * 200))%")
        } else {
            print("note: adb does not reach the phone over Wi-Fi, so there is nothing to compare with")
        }
        try await compare([outcome.savedName: try hash(film)], serial)

        let began = ContinuousClock.now
        let breaks = Breaks(total: UInt64(size.files * size.bytesPerFile))
        let sent = try await FileTransfer(over: link).send(folder, progress: { progress in
            if breaks.isDue(progress.sent) { Task { await temporary.link.closeFiles() } }
        })
        guard sent.missing.isEmpty else { throw CheckFailure("\(sent.missing.count) files missing: \(sent.missing[0])") }
        guard breaks.count == 3 else { throw CheckFailure("the connection broke \(breaks.count) times, expected 3") }
        let seconds = (ContinuousClock.now - began) / .seconds(1)
        print("ok: \(size.files) files in \(text(seconds)) s with 3 breaks, \(text(seconds * 1000 / Double(size.files))) ms each")
        try await compare(Dictionary(uniqueKeysWithValues: sums.map { ("\(sent.savedName)/\($0)", $1) }), serial)
    }

    private func make(_ folder: URL, _ film: URL) throws -> [String: String] {
        var sums: [String: String] = [:]
        for index in 0..<size.files {
            let path = "day \(index % 7)/\(index % 3 == 0 ? "it's" : "é") \(index).bin"
            let file = folder.appendingPathComponent(path)
            if index < 7 { try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true) }
            let data = noise(size.bytesPerFile)
            try data.write(to: file)
            sums[path.precomposedStringWithCanonicalMapping] = Self.hex(SHA256.hash(data: data))
        }
        try noise(size.film).write(to: film)
        return sums
    }

    private func noise(_ count: Int) -> Data {
        var data = Data(count: count)
        data.withUnsafeMutableBytes { if let start = $0.baseAddress { arc4random_buf(start, count) } }
        return data
    }

    private func hash(_ file: URL) throws -> String { Self.hex(SHA256.hash(data: try Data(contentsOf: file, options: .alwaysMapped))) }

    private static func hex(_ digest: SHA256.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }

    private func megabytes(since start: ContinuousClock.Instant) -> Double {
        Double(size.film) / 1_000_000 / ((ContinuousClock.now - start) / .seconds(1))
    }

    private func text(_ number: Double) -> String { String(format: "%.1f", number) }

    private func push(_ file: URL, _ serial: String?) async throws -> Double? {
        guard let serial else { return nil }
        let start = ContinuousClock.now
        let result = try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "push", file.path, "/sdcard/Download/\(name).adb"])
        guard result.exitCode == 0 else { throw CheckFailure("adb push: \(result.stderr)") }
        return megabytes(since: start)
    }

    /// `expected` has the paths below Download. The phone may hold no other file with this check's name.
    private func compare(_ expected: [String: String], _ serial: String) async throws {
        let item = expected.keys.first?.split(separator: "/").first.map(String.init) ?? ""
        let out = try await shell("cd /sdcard/Download && find '\(item)' -type f -exec sha256sum {} +", serial)
        var found: [String: String] = [:]
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1)
            if parts.count == 2 { found[parts[1].trimmingCharacters(in: .whitespaces)] = String(parts[0]) }
        }
        let wrong = expected.filter { found[$0.key] != $0.value }
        guard wrong.isEmpty, found.count == expected.count else {
            throw CheckFailure("\(wrong.count) of \(expected.count) files differ, the phone has \(found.count): \(wrong.keys.sorted().prefix(3))")
        }
        print("ok: \(expected.count) hashes equal")
    }

    private func clean(_ temporary: TemporaryLink) async throws {
        _ = try await shell("rm -rf /sdcard/Download/\(name) /sdcard/Download/\(name).bin /sdcard/Download/\(name).adb", temporary.phone.serial)
        let left = try await shell("ls -a /sdcard/Download | grep -e \(name) -e '^.mirror-transfer-' || true", temporary.phone.serial)
        guard left.isEmpty else { throw CheckFailure("left in Download: \(left)") }
    }

    private func shell(_ command: String, _ serial: String) async throws -> String {
        try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell", command]).stdout
    }
}

/// The cable stays in, so the link would choose it.
private struct WifiOnly: FileLink {
    let link: PhoneLink
    func openFiles() async throws(LinkFailure) -> LinkConnection { try await link.openFiles(on: .lastAddress) }
}

/// Breaks the connection after a quarter, a half and three quarters.
private final class Breaks: @unchecked Sendable {
    private let lock = NSLock()
    private let total: UInt64
    private var done = 0

    init(total: UInt64) { self.total = total }

    var count: Int { lock.withLock { done } }

    func isDue(_ sent: UInt64) -> Bool {
        lock.withLock {
            guard done < 3, sent >= total * UInt64(done + 1) / 4 else { return false }
            done += 1
            return true
        }
    }
}
