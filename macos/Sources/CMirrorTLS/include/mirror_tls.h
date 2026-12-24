// TLS 1.3 for the link. The code is Rust, in macos/MirrorTLS. scripts/build-tls.sh builds it.
//
// The caller owns the socket, which has to be connected and non-blocking. One thread at a time may call handshake and
// read, which wait. Every other function may run beside them on any thread. shutdown(2) on the socket ends all waits.
#ifndef MIRROR_TLS_H
#define MIRROR_TLS_H

#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#pragma clang assume_nonnull begin

typedef struct mirror_tls mirror_tls;

enum {
    /// Everything is queued, and the network is full: call mirror_tls_flush once on a thread that may wait.
    MIRROR_TLS_PENDING = 1,
    /// The connection ended without a word in TLS.
    MIRROR_TLS_CLOSED = -1,
    /// The other side showed another certificate. mirror_tls_peer returns it.
    MIRROR_TLS_WRONG_CERTIFICATE = -2,
    /// The other side sent a TLS alert, whose number is the detail.
    MIRROR_TLS_ALERT = -3,
    MIRROR_TLS_FAILED = -4,
    /// The detail is an errno.
    MIRROR_TLS_IO = -5,
    /// More than 4 MiB wait to be sent.
    MIRROR_TLS_QUEUE_FULL = -6,
};

typedef struct {
    int code;
    int detail;
    /// Ends with NUL.
    char text[200];
} mirror_tls_error;

/// `key` is PKCS #8, `certificate` is this side's and `peer` the only one it accepts, all DER.
/// Null when the key or the certificate cannot be used.
mirror_tls *_Nullable mirror_tls_new(int socket, const uint8_t *key, size_t key_count, const uint8_t *certificate,
                                     size_t certificate_count, const uint8_t *peer, size_t peer_count,
                                     mirror_tls_error *error);
/// No other call may run or follow.
void mirror_tls_free(mirror_tls *tls);

/// 0 or an error. The other side checks our certificate later, so its refusal arrives with the first read.
int mirror_tls_handshake(const mirror_tls *tls, mirror_tls_error *error);
/// The size of the certificate that was refused, which goes to `out` when it fits. 0 when there is none.
size_t mirror_tls_peer(const mirror_tls *tls, uint8_t *_Nullable out, size_t capacity);

/// Waits until `out` holds `count` bytes. Fewer mean that the other side ended the stream, less than 0 is an error.
ssize_t mirror_tls_read(const mirror_tls *tls, uint8_t *out, size_t count, mirror_tls_error *error);

/// Queues the bytes and sends what the network takes. Never waits. 0, MIRROR_TLS_PENDING or an error.
int mirror_tls_write(const mirror_tls *tls, const uint8_t *bytes, size_t count, mirror_tls_error *error);
/// Waits until everything has left.
int mirror_tls_flush(const mirror_tls *tls, mirror_tls_error *error);
/// Tells the other side that nothing follows. Never waits.
void mirror_tls_say_goodbye(const mirror_tls *tls);

#pragma clang assume_nonnull end

#endif
