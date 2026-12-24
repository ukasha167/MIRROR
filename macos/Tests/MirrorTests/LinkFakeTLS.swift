import CryptoKit
import Foundation
import Network
import Security
@testable import MirrorLink

/// `sec_identity_t` never changes after it is made, so threads can share it.
struct TLSIdentity: @unchecked Sendable {
    let value: sec_identity_t
}

/// The phone's side of TLS in the tests. It is Apple's code, so it also checks that ours follows the standard.
enum LinkTLS {
    /// TLS 1.3 with this certificate, and only `peer` gets in.
    static func parameters(
        identity: TLSIdentity, peer expected: Data, queue: DispatchQueue
    ) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv13)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv13)
        sec_protocol_options_set_local_identity(options, identity.value)
        sec_protocol_options_set_peer_authentication_required(options, true)
        // A resumed handshake shows no certificate, so the check below would not run.
        sec_protocol_options_set_tls_resumption_enabled(options, false)
        sec_protocol_options_set_verify_block(options, { _, trust, complete in
            // Names, dates and authorities do not count. The whole certificate has to match.
            let chain = SecTrustCopyCertificateChain(sec_trust_copy_ref(trust).takeRetainedValue()) as? [SecCertificate]
            let actual = chain?.first.map { SecCertificateCopyData($0) as Data }
            complete(actual == expected)
        }, queue)

        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true

        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.preferNoProxies = true
        return parameters
    }
}

extension MacIdentity {
    /// The form Network framework wants, held in memory only.
    func makeTLSIdentity() throws -> TLSIdentity {
        var items: CFArray?
        let password = UUID().uuidString
        let file = try PKCS12.pack(
            key: P256.Signing.PrivateKey(rawRepresentation: privateKey), certificate: certificate, password: password
        )
        // Without kSecImportToMemoryOnly the key would go to the login keychain.
        let options: [CFString: Any] = [kSecImportExportPassphrase: password, kSecImportToMemoryOnly: true]
        let status = SecPKCS12Import(file as CFData, options as CFDictionary, &items)
        guard status == errSecSuccess, let first = (items as? [[CFString: Any]])?.first,
              let found = first[kSecImportItemIdentity] as CFTypeRef?, CFGetTypeID(found) == SecIdentityGetTypeID(),
              let identity = sec_identity_create(found as! SecIdentity) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        return TLSIdentity(value: identity)
    }
}
