use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::crypto::{CryptoProvider, verify_tls13_signature};
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::{CertificateError, DigitallySignedStruct, Error, SignatureScheme};
use std::sync::{Arc, OnceLock};

/// Names, dates and authorities do not count. The whole certificate has to match the one from the pairing, and the
/// phone has to prove that it holds the key.
#[derive(Debug)]
pub struct ExactCertificate {
    expected: Vec<u8>,
    provider: Arc<CryptoProvider>,
    refused: OnceLock<Vec<u8>>,
}

impl ExactCertificate {
    pub fn new(expected: &[u8], provider: Arc<CryptoProvider>) -> Self {
        ExactCertificate { expected: expected.to_vec(), provider, refused: OnceLock::new() }
    }

    /// The certificate that did not match, or nothing.
    pub fn refused(&self) -> &[u8] {
        self.refused.get().map_or(&[], Vec::as_slice)
    }
}

impl ServerCertVerifier for ExactCertificate {
    fn verify_server_cert(
        &self, certificate: &CertificateDer<'_>, _: &[CertificateDer<'_>], _: &ServerName<'_>, _: &[u8], _: UnixTime,
    ) -> Result<ServerCertVerified, Error> {
        if certificate.as_ref() == self.expected {
            return Ok(ServerCertVerified::assertion());
        }
        let _ = self.refused.set(certificate.to_vec());
        Err(Error::InvalidCertificate(CertificateError::ApplicationVerificationFailure))
    }

    fn verify_tls12_signature(
        &self, _: &[u8], _: &CertificateDer<'_>, _: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, Error> {
        Err(Error::General("TLS 1.2, expected TLS 1.3".into()))
    }

    fn verify_tls13_signature(
        &self, message: &[u8], certificate: &CertificateDer<'_>, signature: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, Error> {
        verify_tls13_signature(message, certificate, signature, &self.provider.signature_verification_algorithms)
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.provider.signature_verification_algorithms.supported_schemes()
    }
}
