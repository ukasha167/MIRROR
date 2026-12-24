import CryptoKit
import Foundation

/// The Mac's key and certificate. One pair serves every phone.
///
/// Making one touches no keychain: `PairingStore` decides where the key is kept.
public struct MacIdentity: Sendable, Equatable, Codable {
    /// P-256, the 32 bytes of the private number.
    let privateKey: Data
    /// DER. The phone compares every byte of it.
    public let certificate: Data

    public init() throws {
        let key = P256.Signing.PrivateKey()
        privateKey = key.rawRepresentation
        certificate = try SelfSignedCertificate.make(for: key)
    }
}

/// The part of a certificate's SHA-256 that is enough to tell two apart in a message.
func shortFingerprint(_ certificate: Data) -> String {
    SHA256.hash(data: certificate).prefix(4).map { String(format: "%02x", $0) }.joined()
}
