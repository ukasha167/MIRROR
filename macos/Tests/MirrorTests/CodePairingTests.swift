import CoreImage
import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// Pairing with a QR code, from the button to "Ready", with adb and the phone in memory.
@MainActor
@Suite("Pairing with a QR code", .timeLimit(.minutes(1)))
struct CodePairingTests {
    private static let name = "adb-SER1-AbCdEf"
    private static let device = "\(name)._adb-tls-connect._tcp device model:Pixel_7_Pro"

    /// The name and the password, as the phone reads them.
    private func read(_ text: String?) throws -> (name: String, password: String) {
        let found = try #require(text?.wholeMatch(of: /WIFI:T:ADB;S:([A-Za-z0-9-]+);P:([A-Za-z0-9]+);;/), "\(text ?? "no code")")
        return (String(found.1), String(found.2))
    }

    @Test("A phone scans the code, is set up over Wi-Fi, and is saved under the serial that the cable shows")
    func pairs() async throws {
        try await PhoneConnectorTests.bench { bench in
            #expect(await bench.shows("Connect your phone"))
            #expect(bench.connector.screen?.secondAction == .showCode)
            bench.connector.showCode()
            #expect(bench.connector.screen?.title == "Scan with your phone")
            let code = try read(bench.connector.screen?.code)
            await bench.adb.set(answers: [LinkFakeAdb.answer(bench.phone.identity.certificate, port: Int(bench.port))])
            await bench.adb.setWireless([Self.name + "._adb-tls-connect._tcp": "SER1"], network: "inet 127.0.0.1/8 scope host lo\n")

            // Somebody else pairs another computer in the same Wi-Fi.
            await bench.adb.announce("studio-xyz _adb-tls-pairing._tcp 192.0.2.9:4000", paired: Self.name)
            try await Task.sleep(for: .milliseconds(50))
            #expect(await bench.adb.log.isEmpty)

            await bench.adb.announce("\(code.name) _adb-tls-pairing._tcp 192.0.2.44:4001\n\(Self.name) _adb-tls-connect._tcp 192.0.2.44:4002", paired: Self.name)
            #expect(await linkEventually { await bench.adb.log.contains("connect 192.0.2.44:4002") })
            #expect(await bench.shows("Setting up your phone"))
            #expect(bench.connector.screen?.text == "Keep it in this Wi-Fi.")
            await bench.adb.show(Self.device)
            #expect(await linkEventually { await MainActor.run { bench.connector.facts.setUp == .pictures && bench.connector.facts.isReachable } })
            #expect(await bench.adb.log.first == "pair 192.0.2.44:4001 \(code.password)")
            #expect(await !bench.adb.log.contains { $0.hasPrefix("forward") })
            #expect(await bench.store.phone()?.serial == "SER1")
            #expect(bench.connector.facts.code == nil)
            bench.connector.sessionChanged(.starting)
            bench.connector.sessionChanged(.live)
            #expect(bench.connector.screen?.title == "Ready" && bench.connector.screen?.text == "", "there is no cable to unplug")
        }
    }

    @Test("Mirror's app reads the code: only the phone that tells the password is paired, without Android's settings")
    func pairsWithApp() async throws {
        try await PhoneConnectorTests.bench { bench in
            #expect(await bench.shows("Connect your phone"))
            let mine = "\(Self.name)._adb-tls-connect._tcp"
            await bench.adb.set(answers: [LinkFakeAdb.answer(bench.phone.identity.certificate, port: Int(bench.port))])
            await bench.adb.setWireless([mine: "SER1", "other": "SER2"], network: "inet 127.0.0.1/8 scope host lo\n")
            await bench.adb.show("other device model:Pixel_9\n\(Self.device)")
            bench.connector.showCode()
            let code = try read(bench.connector.screen?.code)
            await bench.adb.setScanned([mine: code.password, "other": "wrong"])
            bench.scans.yield(["mirror-foreign"])
            try await Task.sleep(for: .milliseconds(50))
            #expect(await bench.adb.log.isEmpty)
            bench.scans.yield([code.name])
            #expect(await linkEventually { await MainActor.run { bench.connector.facts.setUp == .pictures && bench.connector.facts.isReachable } })
            #expect(await bench.store.phone()?.serial == "SER1")
            #expect(await !bench.adb.log.contains { $0.hasPrefix("pair") })
        }
    }

    @Test("Mirror's app reads the code, but Android does not let this Mac in: says so, also in the bug report")
    func appWithoutTrust() async throws {
        try await PhoneConnectorTests.bench { bench in
            #expect(await bench.shows("Connect your phone"))
            bench.connector.showCode()
            bench.scans.yield([try read(bench.connector.screen?.code).name])
            let end = bench.clock.now + CodePairing.stepLimit
            #expect(await linkEventually { bench.clock.waits.contains(end) })
            bench.clock.advance(CodePairing.stepLimit)
            #expect(await bench.shows("The set-up did not finish"))
            #expect(bench.connector.screen?.text.hasPrefix("The phone read the code") == true)
            #expect(Advice.lastKind?.hasPrefix("PairingFailure") == true)
        }
    }

    @Test("A phone that refuses, and one that is too old: the reason, then a new code")
    func refused() async throws {
        try await PhoneConnectorTests.bench { bench in
            #expect(await bench.shows("Connect your phone"))
            bench.connector.showCode()
            let first = try read(bench.connector.screen?.code)
            await bench.adb.announce("\(first.name) _adb-tls-pairing._tcp 192.0.2.44:4001", paired: nil)
            #expect(await bench.shows("The set-up did not finish"))
            #expect(bench.connector.screen?.text == "The phone did not accept this Mac. Try again with a new code.")
            bench.connector.tryAgain()
            #expect(await bench.shows("Connect your phone"))

            await bench.adb.set(android: 33)
            bench.connector.showCode()
            let second = try read(bench.connector.screen?.code)
            #expect(second != first)
            await bench.adb.show(Self.device)
            await bench.adb.announce("\(second.name) _adb-tls-pairing._tcp 192.0.2.44:4001\n\(Self.name) _adb-tls-connect._tcp 192.0.2.44:4002", paired: Self.name)
            #expect(await linkEventually { await MainActor.run { bench.connector.screen?.text.hasPrefix("This Android is too old.") == true } })
            #expect(await !bench.adb.log.contains { $0.hasPrefix("push") })
        }
    }

    @Test("Cancel, a closed window, the cable and five minutes each end the code")
    func ends() async throws {
        try await PhoneConnectorTests.bench { bench in
            #expect(await bench.shows("Connect your phone"))
            bench.connector.isWatched = true
            bench.connector.showCode()
            let old = try read(bench.connector.screen?.code)
            bench.connector.endCode()
            #expect(bench.connector.screen?.title == "Connect your phone")
            await bench.adb.announce("\(old.name) _adb-tls-pairing._tcp 192.0.2.44:4001", paired: Self.name)
            try await Task.sleep(for: .milliseconds(50))
            #expect(await bench.adb.log.isEmpty, "the old code is worth nothing")

            bench.connector.showCode()
            bench.connector.isWatched = false
            #expect(bench.connector.facts.code == nil && bench.connector.facts.setUp == nil)

            bench.connector.showCode()
            let end = bench.clock.now + CodePairing.scanLimit
            #expect(await linkEventually { bench.clock.waits.contains(end) })
            bench.clock.advance(CodePairing.scanLimit)
            #expect(await bench.shows("The set-up did not finish"))
            #expect(bench.connector.screen?.text.hasPrefix("No phone scanned the code.") == true)
            bench.connector.tryAgain()

            bench.connector.showCode()
            await bench.adb.show("SER1 device usb:1X model:Pixel_7_Pro")
            #expect(await linkEventually { await MainActor.run { bench.connector.facts.isReachable } })
            #expect(bench.connector.facts.code == nil && !bench.connector.facts.isByCode)
        }
    }

    @Test("A camera reads the picture, and no two codes are the same")
    func picture() throws {
        let code = PairingCode()
        let small = try #require(QRCode.picture(code.text))
        // Drawn as in the window: larger, with a white edge.
        let edge = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 400))
        let large = CIImage(cgImage: small).samplingNearest().transformed(by: .init(scaleX: 320 / CGFloat(small.width), y: 320 / CGFloat(small.width))).transformed(by: .init(translationX: 40, y: 40))
        let reader = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: CIContext(options: [.useSoftwareRenderer: true])))
        let texts = reader.features(in: large.composited(over: edge)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        #expect(texts == [code.text])
        #expect(Set((0..<200).map { _ in PairingCode().text }).count == 200)
    }

    @Test("What the adb server says about services, pairing and connecting")
    func server() async throws {
        func answer(_ text: String) -> String { String(format: "%04x", text.utf8.count) + text }
        let list = "x _adb._tcp 192.0.2.1:5555\nmirror-A _adb-tls-pairing._tcp 192.0.2.44:4001\n"
        let paired = "Successfully paired to 192.0.2.44:4001 [guid=\(Self.name)]"
        let server = try await ScriptedServer([
            "OKAY" + answer("\u{1}\u{2}"), "OKAY" + answer(list),
            "OKAY" + answer(paired), "OKAYFAIL" + answer("Failed: Unable to start pairing client."), "OKAY" + answer("Failed: x"),
            "OKAY" + answer("connected to 192.0.2.44:4002"), "OKAY" + answer("already connected to 192.0.2.44:4002"),
            "OKAY" + answer("failed to connect to '192.0.2.44:4002': Connection refused"),
        ])
        var lists: [[AdbService]] = []
        await #expect(throws: LinkFailure.self) { for try await list in server.adb.services() { lists.append(list) } }
        #expect(lists == [[AdbService(name: "mirror-A", kind: .pairing, address: "192.0.2.44:4001")]])
        #expect(try await server.adb.pair(at: "192.0.2.44:4001", password: "secret") == Self.name)
        for _ in 0..<2 { await #expect(throws: PairingFailure.self) { try await server.adb.pair(at: "192.0.2.44:4001", password: "secret") } }
        for _ in 0..<2 { try await server.adb.connect(to: "192.0.2.44:4002") }
        await #expect(throws: PairingFailure.self) { try await server.adb.connect(to: "192.0.2.44:4002") }
        #expect(server.requests.value[2].hasSuffix("host:pair:secret:192.0.2.44:4001"))
    }
}
