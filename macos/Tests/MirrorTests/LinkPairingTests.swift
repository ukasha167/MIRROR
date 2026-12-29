import Foundation
import Network
import Testing
@testable import MirrorLink

@Suite("Link pairing over USB", .timeLimit(.minutes(1)))
struct LinkPairingTests {
    private let attached = AttachedPhone(serial: "SER1", state: "device", isOnCable: true, model: "Fake Phone")

    @Test("Pushes three files, starts the helper and saves the phone")
    func pairs() async throws {
        let certificate = try MacIdentity().certificate
        let adb = LinkFakeAdb(answers: ["WARNING: linker\n" + LinkFakeAdb.answer(certificate, port: 5000) + "\n"])
        let store = MemoryPairingStore()
        let phone = try await UsbPairing(adb: adb, files: linkHelperFiles).pair(attached, store: store)
        #expect(phone.certificate == certificate && phone.port == 5000 && phone.model == "Fake Phone" && phone.serial == "SER1")
        #expect(await store.phone() == phone)
        let mac = try #require(await store.identity())
        #expect(await adb.log == ["push 3 helper.jar.SER1", "push 5 scrcpy-server.SER1", "move", "push \(mac.certificate.count) mac.crt", "start"])
    }

    @Test("Answers that are refused, and nothing is saved", arguments: [
        ("", "one line of JSON"),
        ("sh: app_process: not found", "one line of JSON"),
        (#"{"running":false}"#, "running: true"),
        (#"{"running":true,"version":"1","port":0,"certificate":""}"#, "a port from 1 to 65535"),
        (#"{"running":true,"version":"1","port":70000,"certificate":""}"#, "a port from 1 to 65535"),
        (#"{"running":true,"version":"","port":1,"certificate":""}"#, "a version"),
        (#"{"running":true,"version":"1","port":1,"certificate":"AAAA"}"#, "a certificate, DER in base64"),
        (#"{"running":true,"version":"1","port":1}"#, "a certificate, DER in base64"),
        (#"{"running":"yes"}"#, "one line of JSON"),
    ])
    func badAnswers(output: String, expected: String) async throws {
        let store = MemoryPairingStore()
        await #expect {
            try await UsbPairing(adb: LinkFakeAdb(answers: [output]), files: linkHelperFiles).pair(attached, store: store)
        } throws: { error in
            guard case .badAnswer(expected, _)? = error as? PairingFailure else { return false }
            return true
        }
        #expect(await store.phone() == nil)
    }

    @Test("The helper's own error, cleaned")
    func helperError() {
        #expect(throws: PairingFailure.helper("mac.crt is [31mmissing")) {
            try HelperAnswer(output: #"{"error":"mac.crt is\u001b[31mmissing\n"}"#)
        }
        #expect(throws: PairingFailure.self) { try HelperAnswer(output: "{" + String(repeating: " ", count: 70000) + "}") }
    }

    @Test("adb's list: only a usable phone on the cable counts")
    func list() {
        let phones = AttachedPhone.list("""
        SER1                   device usb:17825792X product:cheetah model:Pixel_7_Pro device:cheetah transport_id:4
        192.168.1.230:5555     offline product:cheetah model:Pixel_7_Pro transport_id:5
        adb-SER1-AbCdEf._adb-tls-connect._tcp device product:cheetah model:Pixel_7_Pro transport_id:6
        SER2                   unauthorized usb:1 transport_id:7
        SER3                   no permissions; see [http://example.com]
        """)
        #expect(phones.map(\.state) == ["device", "offline", "device", "unauthorized", "no"])
        #expect(phones.filter(\.isUsable) == [AttachedPhone(serial: "SER1", state: "device", isOnCable: true, model: "Pixel 7 Pro")])
        #expect(AttachedPhone.list("\n \nx\n").isEmpty)
    }

    @Test("A paired phone: starts the helper, installs it when its build differs, refuses a new certificate")
    func ensure() async throws {
        let certificate = try MacIdentity().certificate
        let phone = PairedPhone(serial: "SER1", model: "", certificate: certificate, port: 1)
        let good = LinkFakeAdb.answer(certificate)
        for (answers, log) in [
            ([good], ["start"]),
            ([LinkFakeAdb.answer(certificate, version: "0.9-old"), good], ["start", "push 3 helper.jar.SER1", "push 5 scrcpy-server.SER1", "move", "start"]),
            (["Error: could not find class", good], ["start", "push 3 helper.jar.SER1", "push 5 scrcpy-server.SER1", "move", "start"]),
        ] {
            let adb = LinkFakeAdb(answers: answers)
            #expect(try await UsbPairing(adb: adb, files: linkHelperFiles).ensureHelper(for: phone) == 47113)
            #expect(await adb.log == log)
        }
        // The same phone in the Wi-Fi at the same time: no file in common until it is complete.
        let wireless = LinkFakeAdb(answers: ["", good])
        _ = try await UsbPairing(adb: wireless, files: linkHelperFiles).ensureHelper(for: phone, at: "10.0.0.5:5555")
        #expect(await wireless.log == ["start", "push 3 helper.jar.100055555", "push 5 scrcpy-server.100055555", "move", "start"])
        let other = LinkFakeAdb(answers: [LinkFakeAdb.answer(try MacIdentity().certificate)])
        await #expect {
            try await UsbPairing(adb: other, files: linkHelperFiles).ensureHelper(for: phone)
        } throws: { error in
            guard case .otherCertificate? = error as? PairingFailure else { return false }
            return true
        }
    }
}

/// Answers each connection with the next script, as the adb server would.
final class ScriptedServer: Sendable {
    let requests = LinkBox<[String]>([])
    private let answers: LinkBox<[String]>
    private let listener: NWListener
    let port: UInt16

    init(_ script: [String]) async throws {
        let answers = LinkBox(script), requests = requests
        self.answers = answers
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters)
        self.listener = listener
        let queue = DispatchQueue(label: "fake adb")
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            let answer = answers.value.first ?? ""
            answers.edit { if !$0.isEmpty { $0.removeFirst() } }
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                requests.edit { $0.append(String(decoding: data ?? Data(), as: UTF8.self)) }
                connection.send(content: Data(answer.utf8), contentContext: .finalMessage, isComplete: true, completion: .idempotent)
            }
        }
        port = await withCheckedContinuation { done in
            listener.stateUpdateHandler = { state in
                guard state == .ready else { return }
                listener.stateUpdateHandler = nil
                done.resume(returning: listener.port?.rawValue ?? 0)
            }
            listener.start(queue: queue)
        }
    }

    deinit { listener.cancel() }

    var adb: AdbServer { AdbServer(port: port, clock: LinkTestClock(), startServer: {}) }
}

@Suite("adb server socket", .timeLimit(.minutes(1)))
struct LinkAdbServerTests {
    @Test("track-devices gives each list, then ends with the server")
    func track() async throws {
        let first = "SER1 device usb:1 model:A\n", second = "SER1 offline usb:1\n"
        let server = try await ScriptedServer(["OKAY0000" + String(format: "%04x", first.count) + first + String(format: "%04x", second.count) + second])
        var states: [[String]] = []
        await #expect(throws: LinkFailure.self) { for try await list in server.adb.phones() { states.append(list.map(\.state)) } }
        #expect(states == [[], ["device"], ["offline"]])
        #expect(server.requests.value == ["0014host:track-devices-l"])
    }

    @Test("A forward: a new one, one that exists, and an error")
    func forward() async throws {
        let line = "SER1 tcp:6000 tcp:47113\n"
        let server = try await ScriptedServer(["OKAY0000", "OKAYOKAY000555001", "OKAY0018" + line, "FAIL0004gone"])
        #expect(try await server.adb.forward(to: 47113, serial: "SER1") == 55001)
        #expect(try await server.adb.forward(to: 47113, serial: "SER1") == 6000)
        await #expect(throws: PairingFailure.adb("gone")) { try await server.adb.forward(to: 47113, serial: "SER1") }
        #expect(server.requests.value.dropFirst().first == "0028host-serial:SER1:forward:tcp:0;tcp:47113")
    }

    @Test("Garbage from the server is an error")
    func garbage() async throws {
        let server = try await ScriptedServer(["HTTP/1.1 400", "OKAYzzzz", "OK"])
        for _ in 0..<3 {
            await #expect(throws: (any Error).self) { try await server.adb.forward(to: 1, serial: "SER1") }
        }
    }

    @Test("Output of a command and the end of a push")
    func phoneServices() async throws {
        let server = try await ScriptedServer(["OKAYOKAYhello", "OKAYOKAYOKAY\0\0\0\0", "OKAYOKAYFAIL\u{4}\0\0\0full"])
        #expect(try await server.adb.run("x", serial: "SER1") == "hello")
        try await server.adb.push(Data(count: 200_000), to: "/data/local/tmp/x", serial: "SER1")
        await #expect(throws: PairingFailure.adb("full")) { try await server.adb.push(Data(), to: "/x", serial: "SER1") }
    }

    @Test("Starts the server when none listens")
    func start() async throws {
        let started = LinkBox(0)
        let adb = AdbServer(port: 1, clock: LinkTestClock()) { started.edit { $0 += 1 } }
        await #expect(throws: LinkFailure.self) { try await adb.run("x", serial: "SER1") }
        #expect(started.value == 1)
    }
}
