import Foundation
@testable import MirrorLink

/// adb in memory. The fake forward leads to a port that the test chose.
actor LinkFakeAdb: AdbBridge {
    private(set) var log: [String] = []
    private(set) var forwards: [UInt16: UInt16] = [:]
    /// The answers to `run`, in order. The last one repeats.
    private var answers: [String]
    private let localPort: UInt16
    private var feeds: [AsyncThrowingStream<[AttachedPhone], any Error>.Continuation] = []
    private var list: [AttachedPhone] = []

    init(answers: [String] = [], localPort: UInt16 = 1) {
        self.answers = answers
        self.localPort = localPort
    }

    nonisolated func phones() -> AsyncThrowingStream<[AttachedPhone], any Error> {
        AsyncThrowingStream { feed in Task { await add(feed) } }
    }

    private func add(_ feed: AsyncThrowingStream<[AttachedPhone], any Error>.Continuation) {
        feeds.append(feed)
        feed.yield(list)
    }

    /// Somebody reads the list.
    var isWatched: Bool { !feeds.isEmpty }

    /// The list as adb prints it.
    func show(_ text: String) {
        list = AttachedPhone.list(text)
        feeds.forEach { $0.yield(list) }
    }

    func dropServer() {
        feeds.forEach { $0.finish() }
        feeds = []
    }

    func push(_ content: Data, to path: String, serial: String) {
        log.append("push \(content.count) \(path.split(separator: "/").last ?? "")")
    }

    /// What the phone says about its storage, and about its looks.
    private var unlocked = "true"
    private var look = ""
    /// Android's number of its version.
    private var android = 37

    /// What phones without a cable tell about themselves, by adb's name for them.
    private var serials: [String: String] = [:]
    private var network = ""

    /// The password that Mirror's app on a phone has read, by adb's name for the phone.
    private var scanned: [String: String] = [:]
    func setScanned(_ passwords: [String: String]) { scanned = passwords }

    func setWireless(_ serials: [String: String], network: String) { (self.serials, self.network) = (serials, network) }

    func set(unlocked: Bool? = nil, look: String? = nil, answers: [String]? = nil, android: Int? = nil) {
        if let android { self.android = android }
        if let unlocked { self.unlocked = "\(unlocked)" }
        if let look { self.look = look }
        if let answers { self.answers = answers }
    }

    /// While true, `start` and the like do not return.
    private var isHeld = false
    func hold(_ isHeld: Bool) { self.isHeld = isHeld }

    func run(_ command: String, serial: String) async throws -> String {
        if command == "getprop ro.build.version.sdk" { return "\(android)\n" }
        if command.hasPrefix("content call") {
            log.append("scanned \(command.split(separator: " ").last ?? "")")
            return scanned[serial].map { "Result: Bundle[{code=\($0)}]\n" } ?? "Result: null\n"
        }
        if command == "getprop ro.serialno" { return (serials[serial] ?? "") + "\n" }
        if command.hasPrefix("getprop") { return unlocked }
        if command == "ip -f inet addr show" { return network }
        if command.hasPrefix("mv ") {
            log.append("move")
            return "moved\n"
        }
        if command.hasSuffix(" look") {
            log.append("look")
            return look
        }
        log.append(String(command.split(separator: " ").last ?? ""))
        while isHeld { try await Task.sleep(for: .milliseconds(2)) }
        return answers.count > 1 ? answers.removeFirst() : answers.first ?? ""
    }

    func forward(to port: UInt16, serial: String) -> UInt16 {
        log.append("forward \(port)")
        forwards[localPort] = port
        return localPort
    }

    func removeForward(_ localPort: UInt16, serial: String) {
        log.append("remove \(localPort)")
        forwards[localPort] = nil
    }

    // Without a cable

    private var serviceFeeds: [AsyncThrowingStream<[AdbService], any Error>.Continuation] = []
    private var found: [AdbService] = []
    /// Nil: the phone refuses the password.
    var paired: String?

    nonisolated func services() -> AsyncThrowingStream<[AdbService], any Error> {
        AsyncThrowingStream { feed in Task { await add(feed) } }
    }

    private func add(_ feed: AsyncThrowingStream<[AdbService], any Error>.Continuation) {
        serviceFeeds.append(feed)
        feed.yield(found)
    }

    func announce(_ text: String, paired: String?) {
        (found, self.paired) = (AdbService.list(text), paired)
        serviceFeeds.forEach { $0.yield(found) }
    }

    func pair(at address: String, password: String) throws -> String {
        log.append("pair \(address) \(password)")
        guard let paired else { throw PairingFailure.adb("Failed: Wrong password or connection was dropped.") }
        return paired
    }

    func connect(to address: String) { log.append("connect \(address)") }

    static func answer(_ certificate: Data, version: String = "1.0-abc", port: Int = 47113) -> String {
        #"{"running":true,"version":"\#(version)","port":\#(port),"pid":1,"certificate":"\#(certificate.base64EncodedString())","sessions":0,"started":true}"#
    }
}

let linkHelperFiles = HelperFiles(helper: Data(count: 3), scrcpyServer: Data(count: 5), version: "1.0-abc")
