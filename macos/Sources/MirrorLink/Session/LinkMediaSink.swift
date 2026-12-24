/// Takes the picture and the sound of one session.
///
/// The session calls these in order, one at a time, from more than one thread. Each picture stream starts
/// with a configuration and a key frame, also after the session moved to another network. Return
/// quickly: the next message waits.
public protocol LinkMediaSink: Sendable {
    func videoConfig(_ config: VideoConfig)
    func videoFrame(_ frame: VideoFrame)
    func audioConfig(_ config: AudioConfig)
    func audioPacket(_ packet: AudioPacket)
}
