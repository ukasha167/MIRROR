import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox
@testable import MirrorRenderer

/// A short H.265 or H.264 clip made on this Mac, so video tests need no phone.
///
/// Frame `i` is grey except for a white column at `i * width / 16`, so each frame differs from
/// the one before it and every frame after the first depends on earlier ones.
struct SyntheticVideo {
    struct Frame {
        var nals: [Data]
        var isKey: Bool
        var pts: UInt64
    }

    let codec: VideoCodec
    let width: Int
    let height: Int
    var parameterSets: [Data] = []
    var frames: [Frame] = []

    enum Failure: Error { case status(String, OSStatus), noOutput(String) }

    /// False on a Mac with no H.265 encoder, such as some virtual machines.
    static let isAvailable = (try? SyntheticVideo(codec: .h265, width: 320, height: 240, count: 1)) != nil

    /// Encodes `count` frames 16,667 µs apart, starting at `firstPTS`. Only the first is a key frame.
    init(codec: VideoCodec, width: Int, height: Int, count: Int, firstPTS: UInt64 = 1_000_000) throws {
        self.codec = codec
        self.width = width
        self.height = height
        var created: VTCompressionSession?
        let type = codec == .h265 ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264
        let status = VTCompressionSessionCreate(
            allocator: nil, width: Int32(width), height: Int32(height), codecType: type, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
            compressionSessionOut: &created)
        guard let session = created else { throw Failure.status("create encoder", status) }
        defer { VTCompressionSessionInvalidate(session) }
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: 10_000 as CFNumber)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: 4_000_000 as CFNumber)
        let output = Output()
        for index in 0..<count {
            let pts = firstPTS + UInt64(index) * 16_667
            let key = [kVTEncodeFrameOptionKey_ForceKeyFrame: index == 0] as CFDictionary
            let sent = VTCompressionSessionEncodeFrame(
                session, imageBuffer: try Self.picture(width, height, index),
                presentationTimeStamp: CMTime(value: CMTimeValue(pts), timescale: 1_000_000), duration: .invalid,
                frameProperties: key, infoFlagsOut: nil
            ) { status, _, sample in output.add(status, sample) }
            guard sent == noErr else { throw Failure.status("encode", sent) }
        }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        let samples = try output.finish()
        guard samples.count == count, let format = samples.first.flatMap(CMSampleBufferGetFormatDescription) else {
            throw Failure.noOutput("\(samples.count) of \(count) frames")
        }
        parameterSets = Self.parameterSets(format, codec)
        frames = try samples.map { sample in
            let pts = CMSampleBufferGetPresentationTimeStamp(sample).convertScale(1_000_000, method: .roundHalfAwayFromZero)
            let nals = try Self.nals(sample)
            let isKey = nals.contains { codec == .h265 ? (16...23).contains($0[0] >> 1 & 0x3F) : $0[0] & 0x1F == 5 }
            return Frame(nals: nals, isKey: isKey, pts: UInt64(pts.value))
        }
    }

    // MARK: - scrcpy framing

    static let startCode4 = Data([0, 0, 0, 1])
    static let startCode3 = Data([0, 0, 1])

    static func annexB(_ nals: [Data], startCode: Data = startCode4) -> Data {
        nals.reduce(into: Data()) { $0 += startCode + $1 }
    }

    /// What the server sends once every socket is open: the device name and the codec id.
    static func handshake(_ codec: VideoCodec, name: String = "Test phone") -> Data {
        let text = Data(name.utf8.prefix(63))
        return text + Data(count: 64 - text.count) + Data(codec.rawValue.utf8)
    }

    static func size(_ width: UInt32, _ height: UInt32) -> Data { be32(0x8000_0000) + be32(width) + be32(height) }

    static func packet(_ payload: Data, pts: UInt64 = 0, config: Bool = false, key: Bool = false) -> Data {
        header(length: UInt32(payload.count), pts: pts, config: config, key: key) + payload
    }

    static func header(length: UInt32, pts: UInt64 = 0, config: Bool = false, key: Bool = false) -> Data {
        let flags: UInt64 = (config ? 1 << 62 : 0) | (key ? 1 << 61 : 0)
        return be32(UInt32((pts | flags) >> 32)) + be32(UInt32(truncatingIfNeeded: pts)) + be32(length)
    }

    static func be32(_ value: UInt32) -> Data { withUnsafeBytes(of: value.bigEndian) { Data($0) } }

    var sizePacket: Data { Self.size(UInt32(width), UInt32(height)) }
    func configPacket(startCode: Data = startCode4) -> Data {
        Self.packet(Self.annexB(parameterSets, startCode: startCode), config: true)
    }
    func packets(startCode: Data = startCode4) -> [Data] {
        frames.map { Self.packet(Self.annexB($0.nals, startCode: startCode), pts: $0.pts, key: $0.isKey) }
    }
    /// Size, config and every frame: what one run of the phone's encoder sends.
    func run(startCode: Data = startCode4) -> Data {
        packets(startCode: startCode).reduce(sizePacket + configPacket(startCode: startCode), +)
    }

    // MARK: - Encoding

    private final class Output: @unchecked Sendable {
        private let lock = NSLock()
        private var samples: [CMSampleBuffer] = []
        private var failure: OSStatus = noErr

        func add(_ status: OSStatus, _ sample: CMSampleBuffer?) {
            lock.withLock { if let sample, status == noErr { samples.append(sample) } else { failure = status } }
        }
        func finish() throws -> [CMSampleBuffer] {
            try lock.withLock {
                guard failure == noErr else { throw Failure.status("encoder output", failure) }
                return samples
            }
        }
    }

    private static func picture(_ width: Int, _ height: Int, _ index: Int) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        let status = CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &made)
        guard let buffer = made else { throw Failure.status("create picture", status) }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        for plane in 0..<2 {
            guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { throw Failure.noOutput("plane \(plane)") }
            memset(base, plane == 0 ? 90 : 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, plane) * CVPixelBufferGetHeightOfPlane(buffer, plane))
        }
        guard let luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { throw Failure.noOutput("luma") }
        for row in 0..<height {
            memset(luma + row * CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) + (index % 16) * width / 16, 235, width / 16)
        }
        return buffer
    }

    private static func parameterSets(_ format: CMFormatDescription, _ codec: VideoCodec) -> [Data] {
        (0..<(codec == .h265 ? 3 : 2)).compactMap { index in
            var bytes: UnsafePointer<UInt8>?
            var count = 0
            let status = codec == .h265
                ? CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(
                    format, parameterSetIndex: index, parameterSetPointerOut: &bytes, parameterSetSizeOut: &count,
                    parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
                : CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                    format, parameterSetIndex: index, parameterSetPointerOut: &bytes, parameterSetSizeOut: &count,
                    parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
            guard status == noErr, let bytes else { return nil }
            return Data(bytes: bytes, count: count)
        }
    }

    /// The encoder writes each NAL unit after its length: 4 bytes, big-endian.
    private static func nals(_ sample: CMSampleBuffer) throws -> [Data] {
        guard let block = CMSampleBufferGetDataBuffer(sample) else { throw Failure.noOutput("sample data") }
        let bytes = try block.dataBytes()
        var nals: [Data] = [], offset = 0
        while offset + 4 <= bytes.count {
            let length = bytes[offset..<offset + 4].reduce(0) { $0 << 8 | Int($1) }
            nals.append(Data(bytes[offset + 4..<offset + 4 + length]))
            offset += 4 + length
        }
        return nals
    }
}

extension SyntheticVideo {
    /// True when `picture` is frame `index` with nothing missing: grey, with the white column in
    /// the right place, at the top, middle and bottom.
    static func isFrame(_ index: Int, _ picture: CVPixelBuffer) -> Bool {
        CVPixelBufferLockBaseAddress(picture, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard let luma = CVPixelBufferGetBaseAddressOfPlane(picture, 0) else { return false }
        let (width, height) = (CVPixelBufferGetWidth(picture), CVPixelBufferGetHeight(picture))
        let stride = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
        return [height / 8, height / 2, height * 7 / 8].allSatisfy { row in
            (0..<16).allSatisfy { column in
                let x = column * width / 16 + width / 32
                let value = Int(luma.load(fromByteOffset: row * stride + x, as: UInt8.self))
                return abs(value - (column == index % 16 ? 235 : 90)) < 25
            }
        }
    }
}
