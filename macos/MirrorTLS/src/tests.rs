//! What Apple's TLS cannot play in the Swift tests. The fixtures belong to no device: a certificate with its key for
//! the Mac, and one without for the phone.
use super::*;
use rustls::ServerConfig;
use rustls::server::{ClientHello, ResolvesServerCert};
use rustls::sign::CertifiedKey;
use std::net::{TcpListener, TcpStream};
use std::os::fd::AsRawFd;
use std::thread;

const MAC_KEY: &[u8] = include_bytes!("fixtures/mac.pk8");
const MAC: &[u8] = include_bytes!("fixtures/mac.der");
const PHONE: &[u8] = include_bytes!("fixtures/phone.der");

#[derive(Debug)]
struct Always(Arc<CertifiedKey>);
impl ResolvesServerCert for Always {
    fn resolve(&self, _: ClientHello<'_>) -> Option<Arc<CertifiedKey>> {
        Some(self.0.clone())
    }
}

/// Connects to a server that shows `certificate` and signs with `key`, whether they fit or not.
fn handshake(certificate: &[u8], key: &[u8], expected: &[u8]) -> (Result<(), Problem>, Vec<u8>) {
    let provider = Arc::new(rustls::crypto::aws_lc_rs::default_provider());
    let key = provider.key_provider.load_private_key(PrivateKeyDer::try_from(key.to_vec()).unwrap()).unwrap();
    let shown = CertifiedKey::new(vec![CertificateDer::from(certificate.to_vec())], key);
    let config = ServerConfig::builder_with_provider(provider)
        .with_protocol_versions(&[&rustls::version::TLS13])
        .unwrap()
        .with_no_client_auth()
        .with_cert_resolver(Arc::new(Always(Arc::new(shown))));
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let socket = TcpStream::connect(listener.local_addr().unwrap()).unwrap();
    socket.set_nonblocking(true).unwrap();
    let server = thread::spawn(move || {
        let (mut peer, _) = listener.accept().unwrap();
        let mut tls = rustls::ServerConnection::new(Arc::new(config)).unwrap();
        while tls.is_handshaking() && tls.complete_io(&mut peer).is_ok() {}
    });
    let tls = Tls::new(socket.as_raw_fd(), MAC_KEY, MAC, expected).unwrap();
    let result = tls.handshake();
    let refused = tls.verifier.refused().to_vec();
    drop(socket);
    server.join().unwrap();
    (result, refused)
}

#[test]
fn the_right_certificate_with_its_key_gets_in() {
    let (result, refused) = handshake(MAC, MAC_KEY, MAC);
    assert!(result.is_ok());
    assert!(refused.is_empty());
}

#[test]
fn another_certificate_is_refused_and_kept_for_the_message() {
    let (result, refused) = handshake(MAC, MAC_KEY, PHONE);
    assert_eq!(result.unwrap_err().code, WRONG_CERTIFICATE);
    assert_eq!(refused, MAC);
}

#[test]
fn a_copied_certificate_without_its_key_is_refused() {
    let random = aws_lc_rs::rand::SystemRandom::new();
    let algorithm = &aws_lc_rs::signature::ECDSA_P256_SHA256_ASN1_SIGNING;
    let other = aws_lc_rs::signature::EcdsaKeyPair::generate_pkcs8(algorithm, &random).unwrap();
    let (result, refused) = handshake(PHONE, other.as_ref(), PHONE);
    let problem = result.unwrap_err();
    assert_eq!(problem.code, TLS, "{}", problem.text);
    assert!(refused.is_empty());
}
