import Darwin
import Foundation

/// Where the video bytes come from: a socket, or memory in tests.
protocol VideoByteSource: AnyObject, Sendable {
    /// Blocks until `count` bytes are in `buffer`. Throws when the stream fails first, and
    /// `VideoStreamError.ended` when it ends first.
    func read(_ count: Int, into buffer: UnsafeMutableRawPointer) throws
    /// Makes the read in progress and every later one throw. Any thread may call it.
    func cancel()
}

/// A blocking TCP connection to a port adb forwards on this Mac.
///
/// `cancel` only shuts the socket down. The descriptor closes with the last reference, so a
/// thread still blocked in `recv` can never read from a reused number.
final class LoopbackSocket: VideoByteSource {
    private let fd: Int32

    /// Takes over an open socket.
    init(fd: Int32) { self.fd = fd }

    convenience init(port: UInt16) throws(VideoStreamError) {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw .socketFailed(errno: errno) }
        self.init(fd: fd)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else { throw .socketFailed(errno: errno) }
    }

    deinit { close(fd) }

    func cancel() { shutdown(fd, SHUT_RDWR) }

    /// Reads fail with `EAGAIN` after this long without a byte. 0 waits for ever.
    func setTimeout(seconds: Int) {
        var time = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
    }

    func read(_ count: Int, into buffer: UnsafeMutableRawPointer) throws {
        var done = 0
        while done < count {
            let got = recv(fd, buffer + done, count - done, MSG_WAITALL)
            if got > 0 {
                done += got
            } else if got == 0 {
                throw VideoStreamError.ended(missing: count - done)
            } else if errno != EINTR {
                throw VideoStreamError.socketFailed(errno: errno)
            }
        }
    }
}
