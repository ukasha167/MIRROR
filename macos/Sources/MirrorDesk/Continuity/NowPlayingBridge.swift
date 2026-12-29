import AppKit
import MediaPlayer
import MirrorLink

/// Abstracts macOS Now Playing (`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`) for unit tests.
@MainActor
public protocol NowPlayingSink: AnyObject {
    var onCommand: ((MediaAction) -> Void)? { get set }
    /// Seconds from the start of the song.
    var onSeek: ((TimeInterval) -> Void)? { get set }
    func update(_ item: NowPlayingItem?)
}

/// Publishes phone Now Playing metadata to macOS Control Center and routes Mac media keys
/// (Play/Pause, Next, Previous) to the phone over link 1.18.
@MainActor
public final class SystemNowPlayingSink: NowPlayingSink {
    public var onCommand: ((MediaAction) -> Void)?
    public var onSeek: ((TimeInterval) -> Void)?
    private var isBound = false
    private var targets: [(MPRemoteCommand, Any)] = []

    public init() {}

    public func update(_ item: NowPlayingItem?) {
        let center = MPNowPlayingInfoCenter.default()
        guard let item else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            unbindCommands()
            return
        }
        bindCommandsIfNeeded()
        MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled = item.canSeek
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: item.artist.isEmpty ? item.appLabel : item.artist,
            MPMediaItemPropertyAlbumTitle: item.album,
            MPNowPlayingInfoPropertyPlaybackRate: item.isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: item.position,
        ]
        if item.duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = item.duration
        }
        if let artwork = Self.artwork(item.artwork) { info[MPMediaItemPropertyArtwork] = artwork }
        center.nowPlayingInfo = info
        center.playbackState = item.isPlaying ? .playing : .paused
    }

    /// macOS asks for the picture on a queue of its own. A closure made on the main actor ends the app there.
    nonisolated static func artwork(_ data: Data) -> MPMediaItemArtwork? {
        guard !data.isEmpty, let image = NSImage(data: data) else { return nil }
        let size = image.size.width > 0 ? image.size : CGSize(width: 160, height: 160)
        return MPMediaItemArtwork(boundsSize: size) { @Sendable _ in image }
    }

    private func bindCommandsIfNeeded() {
        guard !isBound else { return }
        isBound = true
        let remote = MPRemoteCommandCenter.shared()
        let pairs: [(MPRemoteCommand, MediaAction)] = [
            (remote.playCommand, .play),
            (remote.pauseCommand, .pause),
            (remote.togglePlayPauseCommand, .toggle),
            (remote.nextTrackCommand, .next),
            (remote.previousTrackCommand, .previous),
        ]
        for (command, action) in pairs {
            command.isEnabled = true
            let token = command.addTarget { @Sendable [weak self] _ in
                Task { @MainActor in self?.onCommand?(action) }
                return .success
            }
            targets.append((command, token))
        }
        // The slider in Control Centre.
        let seek = remote.changePlaybackPositionCommand
        targets.append((seek, seek.addTarget { @Sendable [weak self] event in
            guard let place = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.onSeek?(place) }
            return .success
        }))
    }

    private func unbindCommands() {
        guard isBound else { return }
        isBound = false
        for (command, token) in targets {
            command.removeTarget(token)
            command.isEnabled = false
        }
        targets.removeAll()
    }
}
