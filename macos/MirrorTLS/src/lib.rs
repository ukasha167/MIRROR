//! TLS 1.3 on a connected socket, for Mirror's link. `include/mirror_tls.h` describes each function for Swift.
//!
//! One thread reads and may block in the kernel. Any thread may write and never blocks. The TLS state has one lock,
//! which nobody holds while waiting for the network.
//!
//! Swift opens, shuts down and closes the socket. It has to be non-blocking.

#[cfg(test)]
mod tests;
mod verify;

use rustls::pki_types::{CertificateDer, PrivateKeyDer, ServerName};
use rustls::{CertificateError, ClientConfig, ClientConnection, client::Resumption};
use std::ffi::{c_char, c_int};
use std::io::{self, ErrorKind, Read, Write};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use verify::ExactCertificate;

/// Bytes that may wait for the network. More than any burst of input, so a connection that reaches it is dead.
const SEND_LIMIT: usize = 4 * 1024 * 1024;

const PENDING: c_int = 1;
const CLOSED: c_int = -1;
const WRONG_CERTIFICATE: c_int = -2;
const ALERT: c_int = -3;
const TLS: c_int = -4;
const IO: c_int = -5;
const QUEUE_FULL: c_int = -6;

/// The layout of `mirror_tls_error` in the header.
#[repr(C)]
pub struct TlsError {
    code: c_int,
    detail: c_int,
    text: [c_char; 200],
}

#[derive(Debug)]
struct Problem {
    code: c_int,
    detail: c_int,
    text: String,
}

impl From<rustls::Error> for Problem {
    fn from(error: rustls::Error) -> Self {
        let (code, detail) = match &error {
            rustls::Error::AlertReceived(alert) => (ALERT, u8::from(*alert).into()),
            // `ExactCertificate` says this. Any other complaint, such as a bad proof of the key, is a failure of TLS.
            rustls::Error::InvalidCertificate(CertificateError::ApplicationVerificationFailure) => (WRONG_CERTIFICATE, 0),
            _ => (TLS, 0),
        };
        Problem { code, detail, text: error.to_string() }
    }
}

impl From<io::Error> for Problem {
    fn from(error: io::Error) -> Self {
        let code = match error.kind() {
            ErrorKind::UnexpectedEof | ErrorKind::ConnectionReset | ErrorKind::BrokenPipe | ErrorKind::NotConnected => CLOSED,
            _ => IO,
        };
        Problem { code, detail: error.raw_os_error().unwrap_or(0), text: error.to_string() }
    }
}

/// What one read of the socket brought.
#[derive(PartialEq)]
enum Pulled {
    Bytes,
    Nothing,
    End,
}

/// Reads and writes the socket without owning it.
struct Socket(c_int);

impl Read for &Socket {
    fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
        // SAFETY: the pointer and the length belong to `out`.
        let count = unsafe { libc::recv(self.0, out.as_mut_ptr().cast(), out.len(), 0) };
        usize::try_from(count).map_err(|_| io::Error::last_os_error())
    }
}

impl Write for &Socket {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        // SAFETY: the pointer and the length belong to `bytes`.
        let count = unsafe { libc::send(self.0, bytes.as_ptr().cast(), bytes.len(), 0) };
        usize::try_from(count).map_err(|_| io::Error::last_os_error())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

impl Socket {
    /// Returns when `events` happened, or when someone shut the socket down.
    fn wait(&self, events: libc::c_short) -> io::Result<()> {
        let mut poll = libc::pollfd { fd: self.0, events, revents: 0 };
        // SAFETY: one valid pollfd.
        if unsafe { libc::poll(&mut poll, 1, -1) } >= 0 {
            return Ok(());
        }
        let error = io::Error::last_os_error();
        if error.kind() == ErrorKind::Interrupted { Ok(()) } else { Err(error) }
    }
}

pub struct Tls {
    socket: Socket,
    connection: Mutex<ClientConnection>,
    verifier: Arc<ExactCertificate>,
    /// Someone was told to call `flush`.
    flushing: AtomicBool,
}

impl Tls {
    fn new(socket: c_int, key: &[u8], certificate: &[u8], peer: &[u8]) -> Result<Tls, rustls::Error> {
        let provider = Arc::new(rustls::crypto::aws_lc_rs::default_provider());
        let verifier = Arc::new(ExactCertificate::new(peer, provider.clone()));
        let key = PrivateKeyDer::try_from(key.to_vec()).map_err(|e| rustls::Error::General(e.into()))?;
        let mut config = ClientConfig::builder_with_provider(provider)
            .with_protocol_versions(&[&rustls::version::TLS13])?
            .dangerous()
            .with_custom_certificate_verifier(verifier.clone())
            .with_client_auth_cert(vec![CertificateDer::from(certificate.to_vec())], key)?;
        // A resumed handshake shows no certificate, so the check would not run.
        config.resumption = Resumption::disabled();
        // The name is never sent and never checked.
        config.enable_sni = false;
        let name = ServerName::try_from("mirror").map_err(|e| rustls::Error::General(e.to_string()))?;
        let mut connection = ClientConnection::new(Arc::new(config), name)?;
        connection.set_buffer_limit(Some(SEND_LIMIT));
        Ok(Tls { socket: Socket(socket), connection: Mutex::new(connection), verifier, flushing: AtomicBool::new(false) })
    }

    fn lock(&self) -> MutexGuard<'_, ClientConnection> {
        self.connection.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Sends what waits. False when the network takes no more now.
    fn push(&self, tls: &mut ClientConnection) -> io::Result<bool> {
        while tls.wants_write() {
            match tls.write_tls(&mut &self.socket) {
                Ok(_) => {}
                Err(e) if e.kind() == ErrorKind::WouldBlock || e.raw_os_error() == Some(libc::ENOBUFS) => return Ok(false),
                Err(e) if e.kind() == ErrorKind::Interrupted => {}
                Err(e) => return Err(e),
            }
        }
        Ok(true)
    }

    /// Takes some of what the network has.
    fn pull(&self, tls: &mut ClientConnection) -> Result<Pulled, Problem> {
        match tls.read_tls(&mut &self.socket) {
            Ok(0) => return Ok(Pulled::End),
            Ok(_) => {}
            Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::Interrupted) => return Ok(Pulled::Nothing),
            Err(e) => return Err(e.into()),
        }
        if let Err(error) = tls.process_new_packets() {
            // Tells the phone why.
            let _ = self.push(tls);
            return Err(error.into());
        }
        Ok(Pulled::Bytes)
    }

    fn handshake(&self) -> Result<(), Problem> {
        loop {
            let events = {
                let mut tls = self.lock();
                let sent = self.push(&mut tls)?;
                if !tls.is_handshaking() && sent {
                    return Ok(());
                }
                if sent { libc::POLLIN } else { libc::POLLOUT }
            };
            self.socket.wait(events)?;
            if events == libc::POLLIN && self.pull(&mut self.lock())? == Pulled::End {
                return Err(io::Error::from(ErrorKind::UnexpectedEof).into());
            }
        }
    }

    /// Fills `out`. Fewer bytes mean that the phone ended the stream politely.
    fn read(&self, out: &mut [u8]) -> Result<usize, Problem> {
        let mut have = 0;
        // The rest of a message is often here already. Asking first would double the system calls.
        let mut has_more = false;
        loop {
            {
                let mut tls = self.lock();
                while have < out.len() {
                    match tls.reader().read(&mut out[have..]) {
                        Ok(0) => return Ok(have),
                        Ok(count) => have += count,
                        Err(e) if e.kind() == ErrorKind::WouldBlock => break,
                        Err(e) => return Err(e.into()),
                    }
                }
            }
            if have == out.len() {
                return Ok(have);
            }
            if !has_more {
                self.socket.wait(libc::POLLIN)?;
            }
            // At the end the next turn of the loop finds out whether it was a polite one.
            has_more = self.pull(&mut self.lock())? == Pulled::Bytes;
        }
    }

    /// True when the caller has to arrange one call of `flush`.
    fn write(&self, bytes: &[u8]) -> Result<bool, Problem> {
        let mut tls = self.lock();
        if tls.writer().write(bytes)? < bytes.len() {
            return Err(Problem { code: QUEUE_FULL, detail: 0, text: format!("more than {SEND_LIMIT} bytes wait") });
        }
        Ok(!self.push(&mut tls)? && !self.flushing.swap(true, Ordering::Relaxed))
    }

    fn flush(&self) -> Result<(), Problem> {
        loop {
            {
                let mut tls = self.lock();
                let sent = self.push(&mut tls);
                if !matches!(sent, Ok(false)) {
                    // Still under the lock, so that a later `write` cannot miss it.
                    self.flushing.store(false, Ordering::Relaxed);
                    return sent.map(|_| ()).map_err(Problem::from);
                }
            }
            self.socket.wait(libc::POLLOUT)?;
        }
    }

    fn say_goodbye(&self) {
        let mut tls = self.lock();
        tls.send_close_notify();
        let _ = self.push(&mut tls);
    }
}

// The C interface

/// # Safety
/// `bytes` points to `count` bytes, or `count` is 0.
unsafe fn slice<'a>(bytes: *const u8, count: usize) -> &'a [u8] {
    if count == 0 { &[] } else { unsafe { std::slice::from_raw_parts(bytes, count) } }
}

/// # Safety
/// `error` is null or points to a `TlsError`.
unsafe fn report(problem: Problem, error: *mut TlsError) -> c_int {
    if let Some(error) = unsafe { error.as_mut() } {
        error.code = problem.code;
        error.detail = problem.detail;
        error.text = [0; 200];
        // One byte less, so that a NUL always ends the text.
        for (to, from) in error.text[..199].iter_mut().zip(problem.text.bytes()) {
            *to = from as c_char;
        }
    }
    problem.code
}

/// # Safety
/// See the header.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mirror_tls_new(
    socket: c_int, key: *const u8, key_count: usize, certificate: *const u8, certificate_count: usize,
    peer: *const u8, peer_count: usize, error: *mut TlsError,
) -> *mut Tls {
    unsafe {
        match Tls::new(socket, slice(key, key_count), slice(certificate, certificate_count), slice(peer, peer_count)) {
            Ok(tls) => Box::into_raw(Box::new(tls)),
            Err(e) => {
                report(e.into(), error);
                std::ptr::null_mut()
            }
        }
    }
}

/// # Safety
/// See the header.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mirror_tls_free(tls: *mut Tls) {
    drop(unsafe { Box::from_raw(tls) });
}

/// # Safety
/// See the header.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mirror_tls_handshake(tls: *const Tls, error: *mut TlsError) -> c_int {
    unsafe { (*tls).handshake().map_or_else(|e| report(e, error), |()| 0) }
}

/// # Safety
/// See the header.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mirror_tls_peer(tls: *const Tls, out: *mut u8, capacity: usize) -> usize {
    let actual = unsafe { (*tls).verifier.refused() };
    if actual.len() <= capacity {
        unsafe { std::ptr::copy_nonoverlapping(actual.as_ptr(), out, actual.len()) };
    }
    actual.len()
}

/// # Safety
/// See the header.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mirror_tls_read(tls: *const Tls, out: *mut u8, count: usize, error: *mut TlsError) -> isize {
    unsafe {
        // Swift's memory may be new. Zeroes make it safe to lend as a slice, and cost far less than the decryption.
        std::ptr::write_bytes(out, 0, count);
        match (*tls).read(std::slice::from_raw_parts_mut(out, count)) {
            Ok(have) => have as isize,
            Err(e) => report(e, error) as isize,
        }
    }
}

/// # Safety
/// See the header.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mirror_tls_write(tls: *const Tls, bytes: *const u8, count: usize, error: *mut TlsError) -> c_int {
    unsafe { (*tls).write(slice(bytes, count)).map_or_else(|e| report(e, error), |pending| if pending { PENDING } else { 0 }) }
}

/// # Safety
/// See the header.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mirror_tls_flush(tls: *const Tls, error: *mut TlsError) -> c_int {
    unsafe { (*tls).flush().map_or_else(|e| report(e, error), |()| 0) }
}

/// # Safety
/// See the header.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mirror_tls_say_goodbye(tls: *const Tls) {
    unsafe { (*tls).say_goodbye() }
}
