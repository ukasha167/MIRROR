/// Makes one stream of media from the routes of a session.
///
/// Routes are numbered in the order they were opened. The active route delivers. A newer one only
/// waits: its first key frame makes it the active route, and nothing from the older one passes after
/// that. So the caller never sees two streams, and no stream starts on a frame that needs another.
struct MediaGate: Sendable {
    enum Output: Equatable, Sendable {
        /// The route delivers from now on. Close every older one.
        case tookOver(route: Int)
        case videoConfig(VideoConfig)
        case videoFrame(VideoFrame)
        case audioConfig(AudioConfig)
        case audioPacket(AudioPacket)
    }

    private struct Waiting {
        let route: Int
        var video: VideoConfig?
        var audio: AudioConfig?
    }

    private var active: Int?
    private var needsKeyFrame = true
    private var hasSound = false
    private var waiting: Waiting?

    mutating func pass(_ message: LinkMessage, from route: Int) -> [Output] {
        if route == active { return passActive(message) }
        if let active, route < active { return [] }
        return hold(message, from: route)
    }

    private mutating func passActive(_ message: LinkMessage) -> [Output] {
        switch message {
        case .videoConfig(let config):
            needsKeyFrame = true
            return [.videoConfig(config)]
        case .videoFrame(let frame):
            if needsKeyFrame, !frame.keyFrame { return [] }
            needsKeyFrame = false
            return [.videoFrame(frame)]
        case .audioConfig(let config):
            hasSound = true
            return [.audioConfig(config)]
        case .audioPacket(let packet):
            return hasSound ? [.audioPacket(packet)] : []
        default:
            return []
        }
    }

    private mutating func hold(_ message: LinkMessage, from route: Int) -> [Output] {
        if let waiting, route < waiting.route { return [] }
        var held = waiting.flatMap { $0.route == route ? $0 : nil } ?? Waiting(route: route)
        defer { waiting = active == route ? nil : held }
        switch message {
        case .videoConfig(let config):
            held.video = config
        case .audioConfig(let config):
            held.audio = config
        case .videoFrame(let frame) where frame.keyFrame:
            guard let config = held.video else { break }
            active = route
            needsKeyFrame = false
            hasSound = held.audio != nil
            return [.tookOver(route: route), .videoConfig(config), .videoFrame(frame)] + (held.audio.map { [.audioConfig($0)] } ?? [])
        default:
            break
        }
        return []
    }
}
