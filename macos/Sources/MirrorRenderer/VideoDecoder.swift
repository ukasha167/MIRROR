import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

/// Turns packets into pictures with the Mac's video decoder.
///
/// One thread calls `decode` and `finish`. Pictures come out on a VideoToolbox thread, in order.
/// A packet that cannot be decoded, and every later one that builds on it, gives no picture.
final class VideoDecoder: @unchecked Sendable {
    private let codec: VideoCodec
    private let onPicture: @Sendable (CVPixelBuffer, CMTime) -> Void
    /// Nothing can be shown before the next key frame.
    private let onLost: @Sendable (VideoPacketError) -> Void

    // Only the calling thread touches these two.
    private var format: CMFormatDescription?
    private var session: VTDecompressionSession?

    private let lock = NSLock()
    private var gate = KeyFrameGate()
    /// A decoder that reported an error may refuse good frames too, so the next key frame gets
    /// a new one.
    private var sessionFailed = false

    init(codec: VideoCodec, onPicture: @escaping @Sendable (CVPixelBuffer, CMTime) -> Void,
         onLost: @escaping @Sendable (VideoPacketError) -> Void) {
        self.codec = codec
        self.onPicture = onPicture
        self.onLost = onLost
    }

    deinit { if let session { VTDecompressionSessionInvalidate(session) } }

    /// Takes over the packet's buffer and rewrites its start codes.
    func decode(_ packet: VideoPacket) {
        var run: Int?
        do {
            let units = try AnnexB.units(in: packet.payload, codec: codec)
            let frame = units.filter { !codec.parameterSetTypes.contains($0.type) }
            // Some encoders repeat the parameter sets in front of each key frame.
            if packet.isConfig || frame.count < units.count { try configure(units, packet.payload) }
            guard !packet.isConfig, !frame.isEmpty else { return }
            run = lock.withLock { gate.admit(isKey: packet.isKey) }
            guard let run else { throw VideoPacketError.notAKeyFrame }
            try submit(frame, of: packet, run: run)
        } catch {
            lose(error as? VideoPacketError ?? .noPicture, run: run)
        }
    }

    /// Waits for the pictures still in the decoder, then closes it.
    func finish() {
        guard let session else { return }
        VTDecompressionSessionWaitForAsynchronousFrames(session)
        VTDecompressionSessionInvalidate(session)
        self.session = nil
    }

    private func configure(_ units: [NALUnit], _ payload: PacketBuffer) throws {
        let new = Result { try AnnexB.format(units, in: payload, codec: codec) }
        if let format, let new = try? new.get(), CMFormatDescriptionEqual(format, otherFormatDescription: new) { return }
        // Also when the new config is bad: the frames after it do not fit the old one.
        lock.withLock { gate.restart() }
        finish()
        format = nil
        format = try new.get()
    }

    /// `run` is nil when the packet never reached the decoder. It still breaks the current run.
    private func lose(_ error: VideoPacketError, run: Int?) {
        let ended = lock.withLock {
            if case .notAKeyFrame = error { return true }
            sessionFailed = true
            return gate.lose(run: run)
        }
        if ended { onLost(error) }
    }

    private func submit(_ units: [NALUnit], of packet: VideoPacket, run: Int) throws {
        guard let format else { throw VideoPacketError.noConfig }
        if packet.isKey, lock.withLock({ defer { sessionFailed = false }; return sessionFailed }) { finish() }
        let session = try session ?? makeSession(format)
        self.session = session
        let sample = try sampleBuffer(units, of: packet, format)
        let status = VTDecompressionSessionDecodeFrame(
            session, sampleBuffer: sample, flags: [._EnableAsynchronousDecompression, ._1xRealTimePlayback],
            infoFlagsOut: nil
        ) { [weak self] status, _, picture, pts, _ in
            self?.decoded(status, picture, pts, run)
        }
        guard status == noErr else { throw VideoPacketError.videoToolbox(step: "decoding", status) }
    }

    private func decoded(_ status: OSStatus, _ picture: CVImageBuffer?, _ pts: CMTime, _ run: Int) {
        guard status == noErr, let picture else {
            return lose(status == noErr ? .noPicture : .videoToolbox(step: "decoding", status), run: run)
        }
        guard lock.withLock({ gate.mayShow(run: run) }) else { return }
        onPicture(picture, pts)
    }

    private func makeSession(_ format: CMFormatDescription) throws -> VTDecompressionSession {
        // No pixel format: the decoder picks its own, which costs least. The IOSurface is what
        // the window shows.
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        var session: VTDecompressionSession?
        let status = VTDecompressionSessionCreate(
            allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: attributes,
            outputCallback: nil, decompressionSessionOut: &session)
        guard status == noErr, let session else { throw VideoPacketError.videoToolbox(step: "opening the decoder", status) }
        VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        return session
    }

    private func sampleBuffer(
        _ units: [NALUnit], of packet: VideoPacket, _ format: CMFormatDescription
    ) throws -> CMSampleBuffer {
        let (data, range) = try AnnexB.lengthPrefixed(units, in: packet.payload)
        var block: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: data.bytes, blockLength: data.count, blockAllocator: kCFAllocatorMalloc,
            customBlockSource: nil, offsetToData: range.lowerBound, dataLength: range.count, flags: 0,
            blockBufferOut: &block)
        guard status == noErr, let block else { throw VideoPacketError.videoToolbox(step: "wrapping a frame", status) }
        // The block buffer frees the memory from here on.
        data.handOver()
        var timing = CMSampleTimingInfo(
            duration: .invalid, presentationTimeStamp: CMTime(value: CMTimeValue(packet.pts), timescale: 1_000_000),
            decodeTimeStamp: .invalid)
        var size = range.count
        var sample: CMSampleBuffer?
        status = CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
        guard status == noErr, let sample else { throw VideoPacketError.videoToolbox(step: "wrapping a frame", status) }
        return sample
    }
}
