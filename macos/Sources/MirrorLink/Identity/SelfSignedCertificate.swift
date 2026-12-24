import CryptoKit
import Foundation

/// The certificate the Mac shows to the phone. The phone compares all of it with the copy from
/// pairing, so its name and dates carry no meaning and it never expires.
enum SelfSignedCertificate {
    static func make(for key: P256.Signing.PrivateKey) throws -> Data {
        let ecdsaWithSHA256 = DER.sequence(DER.object(1, 2, 840, 10045, 4, 3, 2))
        // A fixed name: the certificate must not tell the network who owns this Mac.
        let name = DER.sequence(DER.set(DER.sequence(DER.object(2, 5, 4, 3), DER.utf8("Mirror"))))
        let serial = UUID().uuid
        let body = DER.sequence(
            DER.tagged(0, DER.integer(2)), // X.509 version 3
            DER.positiveInteger(withUnsafeBytes(of: serial) { Data($0) }),
            ecdsaWithSHA256,
            name,
            // Starts long ago, so a phone with a wrong clock still accepts it. RFC 5280 gives the
            // end date for "no expiry" and the format of each date.
            DER.sequence(DER.element(0x17, Data("200101000000Z".utf8)), DER.generalizedTime("99991231235959Z")),
            name,
            key.publicKey.derRepresentation
        )
        let signature = try key.signature(for: body)
        return DER.sequence(body, ecdsaWithSHA256, DER.bits(signature.derRepresentation))
    }
}
