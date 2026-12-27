import Foundation
import NearbyShare
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// What the user reads says what happened and what to do, and holds nothing technical.
@Suite("Advice about errors")
struct AdviceTests {
    static let errors: [any Error] = [
        LinkFailure.wrongPhoneCertificate(expected: "SECRET", actual: "SECRET"), LinkFailure.macCertificateRefused(alert: 46),
        LinkFailure.badMacIdentity("SECRET"), LinkFailure.tls("SECRET"), LinkFailure.refused("SECRET"), LinkFailure.unreachable("SECRET"),
        LinkFailure.localNetworkDenied, LinkFailure.silent(waitingFor: "SECRET", after: .seconds(3)),
        LinkFailure.versionMismatch(phone: "SECRET", mac: 1), LinkFailure.phone(.tooManySessions, "SECRET"),
        LinkFailure.closed(waitingFor: "SECRET"), LinkFailure.sendQueueFull(9), LinkFailure.notConnected, LinkFailure.notPaired,
        LinkFailure.cancelled, FileTransferFailure.cannotRead("SECRET"), FileTransferFailure.noSpace("SECRET"),
        FileTransferFailure.nothingArrived("SECRET"), FileTransferFailure.notSaved("SECRET"), TransferTarget.FolderNeedsLink(),
        CommandError.failed(command: "adb -s SECRET", exitCode: 1, stderr: "SECRET"), CommandError.notFound(tool: "SECRET", searched: []),
        PhoneLocatorError.noPhone, PhoneLocatorError.unauthorized(serial: "SECRET"), NearbyError.protocolError("SECRET"),
        NearbyError.canceled(reason: .notEnoughSpace), NearbyError.canceled(reason: .timedOut), CocoaError(.fileWriteOutOfSpace),
        ControlSessionError.socket("SECRET"),
    ]

    @Test("Two sentences or more, without what the program said", arguments: errors.indices)
    func plain(index: Int) {
        let advice = Advice(Self.errors[index])
        #expect(advice.what.hasSuffix(".") && advice.toDo.hasSuffix("."))
        for word in ["SECRET", "adb", "TLS", "helper", "certificate", "socket", "nil"] { #expect(!advice.text.contains(word), "\(advice.text)") }
    }

    @Test("A bug report names the kind of the error, never what it holds") func kind() {
        for error in Self.errors { #expect(!Advice.kind(of: error).contains("SECRET")) }
        #expect(Advice.kind(of: LinkFailure.tls("SECRET")) == "LinkFailure.tls")
        #expect(Advice.kind(of: LinkFailure.notPaired) == "LinkFailure.notPaired")
    }

    @Test("Every end of the Wi-Fi set-up says what to do") func wifi() {
        let hidden = CompanionSetup.Outcome.notApproved(reason: "network name hidden (location off or not granted)")
        #expect(hidden.advice.contains("Location"))
        #expect(CompanionSetup.Outcome.notApproved(reason: "not on Wi-Fi (mobile data)").advice.contains("Join one"))
        #expect(!CompanionSetup.Outcome.failed("SECRET").advice.contains("SECRET"))
    }

    @Test("Finder gets both parts") func finder() {
        let error = Advice(PhoneFetchFailure.damaged).error
        #expect(error.localizedDescription == "It did not arrive whole, so Mirror deleted it.")
        #expect(error.localizedRecoverySuggestion == "Try again.")
    }
}
