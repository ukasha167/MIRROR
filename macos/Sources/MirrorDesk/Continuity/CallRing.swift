import AppKit
import AVFoundation

/// Rings while a call waits on the Mac.
@MainActor
protocol CallRinging: AnyObject {
    func start()
    func stop()
}

@MainActor
final class CallRing: CallRinging {
    /// macOS has it for FaceTime. The file is not ours to ship, so without it a system sound repeats.
    private static let tones = "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources/Ringtones"
    private var player: AVAudioPlayer?
    private var sound: NSSound?

    func start() {
        guard player == nil, sound == nil else { return }
        for name in ["Reflection", "Opening"] {
            guard let player = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: "\(Self.tones)/\(name).m4r")) else { continue }
            player.numberOfLoops = -1
            if player.play() { return self.player = player }
        }
        sound = NSSound(named: "Submarine")
        sound?.loops = true
        sound?.play()
    }

    func stop() {
        player?.stop()
        sound?.stop()
        (player, sound) = (nil, nil)
    }
}
