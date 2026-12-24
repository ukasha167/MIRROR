import CryptoKit
import Foundation
import Security
import Testing
@testable import MirrorLink

@Suite("Link identity")
struct LinkIdentityTests {
    @Test("The certificate holds the key, a fixed name and no expiry")
    func certificate() throws {
        let identity = try MacIdentity()
        let certificate = try #require(SecCertificateCreateWithData(nil, identity.certificate as CFData))
        #expect(SecCertificateCopySubjectSummary(certificate) as String? == "Mirror")
        let key = try #require(SecCertificateCopyKey(certificate))
        let point = try #require(SecKeyCopyExternalRepresentation(key, nil)) as Data
        let own = try P256.Signing.PrivateKey(rawRepresentation: identity.privateKey)
        #expect(point == own.publicKey.x963Representation)
        #expect(SecCertificateCopyNotValidAfterDate(certificate) as Date? ?? .distantPast > Date(timeIntervalSinceNow: 1_000 * 365 * 86400))
    }

    @Test("Two identities differ, a saved one comes back the same and works for TLS")
    func saving() throws {
        let identity = try MacIdentity()
        #expect(try MacIdentity().certificate != identity.certificate)
        let copy = try JSONDecoder().decode(MacIdentity.self, from: JSONEncoder().encode(identity))
        #expect(copy == identity)
        _ = try copy.makeTLSIdentity()
    }

    @Test("A saved key that is damaged gives an error that says what to do")
    func damaged() throws {
        let broken = try JSONDecoder().decode(MacIdentity.self, from: Data(#"{"privateKey":"AAAA","certificate":"AAAA"}"#.utf8))
        #expect { _ = try LinkCredentials(identity: broken, phoneCertificate: Data(), build: "") } throws: { error in
            guard case .badMacIdentity? = error as? LinkFailure else { return false }
            return (error as? LinkFailure)?.recoverySuggestion?.contains("pair it again") == true
        }
    }

    @Test("DER numbers and lengths", arguments: [
        (DER.positiveInteger(Data([0, 0, 0x80])), "02020080"),
        (DER.positiveInteger(Data([0, 0])), "020100"),
        (DER.object(1, 2, 840, 113549, 1, 7, 1), "06092a864886f70d010701"),
        (DER.octets(Data(count: 200)).prefix(3), "0481c8"),
        (DER.octets(Data(count: 300)).prefix(4), "0482012c"),
    ])
    func der(actual: Data, expected: String) {
        #expect(actual == Data(hex: expected))
    }

    @Test("The store makes one identity and keeps it")
    func store() async throws {
        let store = MemoryPairingStore()
        let first = try await store.identityOrNew()
        #expect(try await store.identityOrNew() == first)
    }

    @Test("A pairing saved before the phone told the size of its screen still loads")
    func older() throws {
        let saved = Data(#"{"serial":"SER1","model":"Fake","certificate":"","port":1,"addresses":[]}"#.utf8)
        let phone = try JSONDecoder().decode(PairedPhone.self, from: saved)
        #expect(phone == PairedPhone(serial: "SER1", model: "Fake", certificate: Data(), port: 1) && phone.screen == nil)
    }

    @Test("Addresses: latest first, no repeats, at most four")
    func addresses() {
        var phone = PairedPhone(serial: "SER1", model: "Fake", certificate: Data(), port: 1)
        for address in ["a", "b", "c", "a", "d", "e"] { phone.remember(address) }
        #expect(phone.addresses == ["e", "d", "a", "c"])
    }
}
