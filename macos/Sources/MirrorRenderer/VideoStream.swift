import CoreMedia
import CoreVideo
import Foundation

/// One video socket from its first byte after the dummy byte to its end: a thread that reads
/// and a decoder. The thread sleeps in the kernel until the phone sends something.
final class VideoStream: @unchecked Sendable {
    enum Event {
        case opened(deviceName: String, codec: VideoCodec)
        case size(width: Int, height: Int)
        case picture(CVPixelBuffer, CMTime)
        /// Nothing new can be shown before the next key frame. Comes once per dropped packet.
        case needsKeyFrame(VideoPacketError)
        case keyFrame
        /// The last event. Nothing follows a `stop`, not even this.
        case ended(any Error)
    }

    private let source: any VideoByteSource
    private let onEvent: @Sendable (Event) -> Void
    private let lock = NSLock()
    private var stopped = false

    /// `onEvent` runs on the reading thread, and on a VideoToolbox thread for pictures.
    init(source: any VideoByteSource, onEvent: @escaping @Sendable (Event) -> Void) {
        self.source = source
        self.onEvent = onEvent
    }

    func start() {
        let thread = Thread { [self] in run() }
        thread.name = "Mirror video"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() {
        lock.withLock { stopped = true }
        source.cancel()
    }

    private func send(_ event: Event) {
        guard !lock.withLock({ stopped }) else { return }
        onEvent(event)
    }

    private func run() {
        do {
            let reader = VideoReader(source: source)
            let (name, codec) = try reader.handshake()
            send(.opened(deviceName: name, codec: codec))
            let decoder = VideoDecoder(
                codec: codec, onPicture: { [weak self] in self?.send(.picture($0, $1)) },
                onLost: { [weak self] in self?.send(.needsKeyFrame($0)) })
            defer { decoder.finish() }
            while true {
                // This thread has no run loop to empty the pool.
                try autoreleasepool {
                    switch try reader.next() {
                    case .size(let width, let height):
                        send(.size(width: width, height: height))
                    case .packet(let packet):
                        if packet.isKey { send(.keyFrame) }
                        decoder.decode(packet)
                    }
                }
            }
        } catch {
            source.cancel()
            send(.ended(error))
        }
    }
}
