import CryptoKit
import Foundation

/// What a connection needs to prove who the Mac is and to check who the phone is.
public struct LinkCredentials: Sendable {
    /// PKCS #8, in memory only.
    let key: Data
    let certificate: Data
    let phoneCertificate: Data
    /// This Mac's build, for the phone's log.
    let build: String

    public init(identity: MacIdentity, phoneCertificate: Data, build: String) throws(LinkFailure) {
        do {
            key = try P256.Signing.PrivateKey(rawRepresentation: identity.privateKey).derRepresentation
        } catch {
            throw .badMacIdentity("\(error)")
        }
        certificate = identity.certificate
        self.phoneCertificate = phoneCertificate
        self.build = build
    }
}
