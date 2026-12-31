import Foundation
import Testing
@testable import MirrorRenderer

/// The video socket's layout, read from memory.
struct VideoWireTests {
    /// Hands out `data` and remembers the largest read asked for.
    final class MemorySource: VideoByteSource, @unchecked Sendable {
        private var data: Data
        private(set) var largestRead = 0

        init(_ data: Data) { self.data = data }

        func read(_ count: Int, into buffer: UnsafeMutableRawPointer) throws {
            largestRead = max(largestRead, count)
            guard data.count >= count else { throw VideoStreamError.ended(missing: count - data.count) }
            data.prefix(count).withUnsafeBytes { if let base = $0.baseAddress { memcpy(buffer, base, count) } }
            data = Data(data.dropFirst(count))
        }

        func cancel() {}
    }

    private func bytes(_ packet: VideoPacket) -> Data { Data(bytes: packet.payload.bytes, count: packet.payload.count) }

    @Test("Device name and codec, then size, config and key frame packets")
    func layout() throws {
        let reader = VideoReader(source: MemorySource(
            SyntheticVideo.handshake(.h265, name: "Galaxy") + SyntheticVideo.size(1080, 2340)
                + SyntheticVideo.packet(Data([1, 2]), config: true)
                + SyntheticVideo.packet(Data([3, 4, 5]), pts: 0x1234_5678_9ABC, key: true)))
        let opened = try reader.handshake()
        #expect(opened.deviceName == "Galaxy" && opened.codec == .h265)
        guard case .size(1080, 2340) = try reader.next() else { Issue.record("no size"); return }
        guard case .packet(let config) = try reader.next(), case .packet(let key) = try reader.next() else {
            Issue.record("no packets"); return
        }
        #expect(config.isConfig && !config.isKey && bytes(config) == Data([1, 2]))
        #expect(!key.isConfig && key.isKey && key.pts == 0x1234_5678_9ABC && bytes(key) == Data([3, 4, 5]))
        #expect(throws: VideoStreamError.ended(missing: 0)) { _ = try reader.next() }
    }

    @Test("H.264 is accepted. Refused video and unknown codecs are errors.")
    func codecs() throws {
        #expect(try VideoReader(source: MemorySource(SyntheticVideo.handshake(.h264))).handshake().codec == .h264)
        for id: UInt32 in [0, 1, 0x0061_7631] {
            let source = MemorySource(Data(count: 64) + SyntheticVideo.be32(id))
            let expected = id > 1 ? VideoStreamError.unknownCodec(id: id) : .videoRefused(id: id)
            #expect(throws: expected) { _ = try VideoReader(source: source).handshake() }
        }
    }

    @Test("An absurd packet length is refused before any memory is taken for it",
          arguments: [VideoWire.maxPacket + 1, 0x7FFF_FFFF, .max])
    func absurdLength(length: UInt32) {
        let source = MemorySource(SyntheticVideo.header(length: length, key: true) + Data(count: 100))
        #expect(throws: VideoStreamError.packetTooLarge(size: length)) { _ = try VideoReader(source: source).next() }
        #expect(source.largestRead == 12)
    }

    @Test("A size of zero or beyond 8192 is refused", arguments: [(0, 100), (100, 0), (8193, 100), (100, .max)] as [(UInt32, UInt32)])
    func absurdSize(width: UInt32, height: UInt32) {
        let source = MemorySource(SyntheticVideo.size(width, height))
        #expect(throws: VideoStreamError.badSize(width: width, height: height)) { _ = try VideoReader(source: source).next() }
    }

    @Test("A stream that ends inside a header or a payload says how much is missing")
    func truncated() {
        let whole = SyntheticVideo.packet(Data(count: 50))
        for (kept, missing) in [(5, 7), (12, 50), (30, 32)] {
            let reader = VideoReader(source: MemorySource(whole.prefix(kept)))
            #expect(throws: VideoStreamError.ended(missing: missing)) { _ = try reader.next() }
        }
    }
}

/// The blocking socket, over a socket pair.
@Suite(.timeLimit(.minutes(1)))
struct LoopbackSocketTests {
    /// Ends with the reading socket and the descriptor to write to.
    static func pair() throws -> (socket: LoopbackSocket, writer: Int32) {
        var fds: [Int32] = [0, 0]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0)
        var on: Int32 = 1
        setsockopt(fds[1], SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        return (LoopbackSocket(fd: fds[0]), fds[1])
    }

    /// Writes `data` on its own thread in pieces that never line up with packets, then closes.
    static func write(_ data: Data, to fd: Int32) {
        Thread {
            let sizes = [1, 3, 11, 12, 13, 5000, 7, 1460, 70_000]
            var offset = 0, turn = 0
            data.withUnsafeBytes { raw in
                while offset < raw.count, let base = raw.baseAddress {
                    let sent = send(fd, base + offset, min(sizes[turn % sizes.count], raw.count - offset), 0)
                    guard sent > 0 else { break }
                    offset += sent
                    turn += 1
                }
            }
            close(fd)
        }.start()
    }

    @Test("Reads come back whole however the bytes arrive, and the end is reported")
    func chunks() throws {
        let data = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let (socket, writer) = try Self.pair()
        Self.write(data, to: writer)
        var got = Data(count: 0)
        for count in [1, 12, 199_000, 900] {
            var part = Data(count: count)
            try part.withUnsafeMutableBytes { if let base = $0.baseAddress { try socket.read(count, into: base) } }
            got += part
        }
        #expect(got == data.prefix(199_913))
        var rest = [UInt8](repeating: 0, count: 100)
        #expect(throws: VideoStreamError.ended(missing: 13)) { try socket.read(100, into: &rest) }
    }

    @Test("Cancel wakes a read that waits for a still phone")
    func cancel() async throws {
        let (socket, writer) = try Self.pair()
        defer { close(writer) }
        let done = Flag()
        Thread {
            var byte: UInt8 = 0
            do { try socket.read(1, into: &byte) } catch { done.set() }
        }.start()
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(!done.isSet)
        socket.cancel()
        #expect(await eventually { done.isSet })
    }

    @Test("A server that takes the connection and says nothing is an error, not a second try")
    func silentServer() async throws {
        #expect(try await ScrcpyAdbTransport.connectVideo(port: ScrcpyAdbTransport.allocateLoopbackPort()) == nil)
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(listener) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        // The system picks the port. One that this test chose before could go to another test in between.
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        var length = socklen_t(16)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, 16) == 0 && getsockname(listener, $0, &length) == 0 }
        }
        try #require(bound && listen(listener, 1) == 0)
        let port = UInt16(bigEndian: address.sin_port)
        await #expect(throws: ScrcpyStreamError.self) { _ = try await ScrcpyAdbTransport.connectVideo(port: port, timeout: 1) }
    }
}

final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}
