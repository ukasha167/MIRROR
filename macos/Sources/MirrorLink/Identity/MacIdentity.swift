import CryptoKit
import Foundation
import Security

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

    /// The form Network framework wants, held in memory only.
    func makeTLSIdentity() throws(LinkFailure) -> TLSIdentity {
        var items: CFArray?
        do {
            let password = UUID().uuidString
            let file = try PKCS12.pack(
                key: P256.Signing.PrivateKey(rawRepresentation: privateKey),
                certificate: certificate,
                password: password
            )
            // Without kSecImportToMemoryOnly the key would go to the login keychain.
            let options: [CFString: Any] = [kSecImportExportPassphrase: password, kSecImportToMemoryOnly: true]
            let status = SecPKCS12Import(file as CFData, options as CFDictionary, &items)
            guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        } catch {
            throw .badMacIdentity("\(error)")
        }
        guard let first = (items as? [[CFString: Any]])?.first, let found = first[kSecImportItemIdentity] as CFTypeRef?,
              CFGetTypeID(found) == SecIdentityGetTypeID() else {
            throw .badMacIdentity("The import returned no identity.")
        }
        // The type id was checked above. Swift has no conditional cast for this type.
        let identity = found as! SecIdentity
        guard let result = sec_identity_create(identity) else { throw .badMacIdentity("sec_identity_create returned nil.") }
        return TLSIdentity(value: result)
    }
}

/// The part of a certificate's SHA-256 that is enough to tell two apart in a message.
func shortFingerprint(_ certificate: Data) -> String {
    SHA256.hash(data: certificate).prefix(4).map { String(format: "%02x", $0) }.joined()
}
