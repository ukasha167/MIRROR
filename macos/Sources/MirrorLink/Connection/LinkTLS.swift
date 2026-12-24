import Foundation
import Network
import os
import Security

/// What a connection needs to prove who the Mac is and to check who the phone is.
public struct LinkCredentials: Sendable {
    let identity: TLSIdentity
    let phoneCertificate: Data
    /// This Mac's build, for the phone's log.
    let build: String

    public init(identity: MacIdentity, phoneCertificate: Data, build: String) throws(LinkFailure) {
        self.identity = try identity.makeTLSIdentity()
        self.phoneCertificate = phoneCertificate
        self.build = build
    }
}

/// `sec_identity_t` never changes after it is made, so threads can share it.
struct TLSIdentity: @unchecked Sendable {
    let value: sec_identity_t
}

enum LinkTLS {
    /// TLS 1.3 with our certificate. `refused` is set when the other side showed a wrong one.
    static func parameters(
        identity: TLSIdentity, peer expected: Data, queue: DispatchQueue,
        refused: OSAllocatedUnfairLock<LinkFailure?> = OSAllocatedUnfairLock(initialState: nil)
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
            if actual != expected {
                refused.withLock {
                    $0 = .wrongPhoneCertificate(
                        expected: shortFingerprint(expected), actual: actual.map(shortFingerprint) ?? "missing"
                    )
                }
            }
            complete(actual == expected)
        }, queue)

        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        // An idle link has no pings, so a phone that walked away would stay "ready" for ever. One
        // packet every two minutes costs its battery nothing that can be measured.
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 120
        tcp.keepaliveInterval = 10
        tcp.keepaliveCount = 3

        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.preferNoProxies = true
        return parameters
    }

    /// The alerts a TLS server sends about the client's certificate, as Security names them.
    private static let certificateAlerts: Set<OSStatus> = [
        errSSLPeerBadCert, errSSLPeerUnsupportedCert, errSSLPeerCertRevoked, errSSLPeerCertExpired,
        errSSLPeerCertUnknown, errSSLPeerUnknownCA, errSSLPeerAccessDenied, errSSLPeerHandshakeFail,
        errSSLPeerDecryptError, errSSLCertificateRequired,
    ]

    static func failure(_ error: NWError, endpoint: NWEndpoint, waitingFor: String) -> LinkFailure {
        switch error {
        case .posix(.ECONNREFUSED): .refused("\(endpoint)")
        case .posix(.ECONNRESET), .posix(.EPIPE), .posix(.ENOTCONN): .closed(waitingFor: waitingFor)
        case .posix(.ECANCELED): .cancelled
        case .tls(let status) where certificateAlerts.contains(status): .macCertificateRefused(alert: status)
        case .tls(let status) where status == errSSLClosedAbort || status == errSSLClosedNoNotify:
            .closed(waitingFor: waitingFor)
        case .tls(let status): .tls(status)
        default: .unreachable("\(endpoint): \(error.localizedDescription)")
        }
    }
}
