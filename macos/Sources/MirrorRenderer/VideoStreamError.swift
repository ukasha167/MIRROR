import Foundation

/// Why the video socket cannot be read any further. Each one ends the session.
enum VideoStreamError: Error, Equatable, LocalizedError {
    /// The other end closed the socket. `missing` bytes of the current item never came.
    case ended(missing: Int)
    case socketFailed(errno: Int32)
    case outOfMemory(bytes: Int)
    case videoRefused(id: UInt32)
    case unknownCodec(id: UInt32)
    case badSize(width: UInt32, height: UInt32)
    case packetTooLarge(size: UInt32)

    var errorDescription: String? {
        switch self {
        case .ended(0): "the phone ended the session"
        case .ended(let missing): "the phone ended the session with \(missing) bytes of a packet missing"
        case .socketFailed(let code): "video socket failed: \(String(cString: strerror(code)))"
        case .outOfMemory(let bytes): "no memory for a video packet of \(bytes) bytes"
        case .videoRefused(let id): "the phone could not start its video encoder (code \(id))"
        case .unknownCodec(let id): "video codec id 0x\(String(id, radix: 16)), expected h265 or h264"
        case .badSize(let width, let height):
            "video size \(width) x \(height), expected 1 to \(VideoWire.maxSide) on each side"
        case .packetTooLarge(let size): "video packet of \(size) bytes, limit \(VideoWire.maxPacket)"
        }
    }
}

/// Why one packet could not be shown. The stream carries on and waits for a key frame.
enum VideoPacketError: Error, Equatable, CustomStringConvertible {
    case noStartCode(bytes: Int)
    case shortUnit(bytes: Int, expected: Int)
    case tooManyUnits(limit: Int)
    case missingParameterSets(codec: VideoCodec, found: [UInt8])
    case badParameterSets(OSStatus)
    case badSize(width: Int32, height: Int32)
    case noConfig
    case notAKeyFrame
    case videoToolbox(step: String, OSStatus)
    case noPicture

    var description: String {
        switch self {
        case .noStartCode(let bytes): "packet of \(bytes) bytes does not begin with a start code"
        case .shortUnit(let bytes, let expected): "NAL unit of \(bytes) bytes, expected at least \(expected)"
        case .tooManyUnits(let limit): "packet has more than \(limit) NAL units"
        case .missingParameterSets(let codec, let found):
            "\(codec.rawValue) config has NAL types \(found), expected \(codec.parameterSetTypes)"
        case .badParameterSets(let status): "parameter sets refused, status \(status)"
        case .badSize(let width, let height): "config says \(width) x \(height), limit \(VideoWire.maxSide) on each side"
        case .noConfig: "frame arrived before any config packet"
        case .notAKeyFrame: "waiting for a key frame"
        case .videoToolbox(let step, let status): "\(step) failed, status \(status)"
        case .noPicture: "the decoder dropped a frame"
        }
    }
}
