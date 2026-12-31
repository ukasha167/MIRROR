import CoreVideo
import Foundation
import MirrorLink
import MirrorRenderer

/// What a mirror window needs from a session on the phone: a picture out, control messages in.
///
/// `ScrcpyWindowSession` runs it over adb, `LinkWindowSession` over the link. After an end the
/// window may call `start` again.
public protocol WindowSession: AnyObject, Sendable {
    /// Called on the decoder's thread for each picture, in order. Set it before `start`.
    var onPicture: (@Sendable (CVPixelBuffer) -> Void)? { get set }
    /// Called on any thread. Set it before `start`.
    var onEvent: (@Sendable (WindowSessionEvent) -> Void)? { get set }
    /// True when the session moves between cable and Wi-Fi by itself and waits for a phone that is
    /// gone. A window must not restart such a session because the phone's adb serial changed.
    var followsPhone: Bool { get }
    /// True when `openHome` shows Mirror Home, so the Mac needs no launcher of its own.
    var hasHome: Bool { get }
    /// True when `ask` reaches the apps on the display. `noTasks` may still follow.
    var hasTasks: Bool { get }
    /// True when `ask(_: AppRequest)` reaches the helper's app catalog. `noApps` may still follow.
    var hasApps: Bool { get }

    /// Ends a session that still runs, then starts one. `app` opens on a virtual display.
    func start(_ config: NativeMirrorConfig, on phone: PhoneEndpoint, app: String?) async throws
    /// Ends the session on the phone too. No event follows.
    func stop()
    /// Sends one scrcpy control message (see `ScrcpyControlEncoder`), in the order of the calls.
    /// Drops it while no connection is up.
    func sendControl(_ message: Data)
    /// Gives the virtual display another size and density, in order with `sendControl`.
    func resize(_ size: ResizeDisplay)
    /// One step of a gesture with two fingers, in order with `sendControl`. `old` is the same step as plain
    /// touches, for a phone that does not know the message.
    func trackpad(_ step: TrackpadStep, old: [Data])
    /// Typing in the phone's text field, in order with `sendControl`.
    func type(_ input: TextInput)
    /// Stops the pictures, not the sound, and starts them again. It holds until the session ends.
    func pauseVideo(_ isPaused: Bool)
    /// Brings Mirror Home to the front of the display, in order with `sendControl`. The event
    /// `noHome` follows when the phone cannot.
    func openHome()
    /// Asks about the apps on the display, in order with `sendControl`. The answers come as `task`
    /// events, or as `noTasks` when the phone cannot. Without a connection there is no answer.
    func ask(_ request: TaskRequest)
    /// Asks for something about what the display shows, in order with `sendControl`. The answers come as
    /// `screen` events, or as `noBars` when the helper is too old to keep space free.
    func ask(_ request: ScreenRequest)
    /// Asks for installed apps, icons, or launches, in order with `sendControl`. Answers come as `app`
    /// events, or `noApps` when the helper is older than 1.5.
    func ask(_ request: AppRequest)
}

extension WindowSession {
    public var hasHome: Bool { false }
    public var hasTasks: Bool { false }
    public var hasApps: Bool { false }
    /// Over adb there is no helper that knows it.
    public func trackpad(_ step: TrackpadStep, old: [Data]) { old.forEach(sendControl) }
    /// Over adb no text field is reported, so nothing is typed into one.
    public func type(_ input: TextInput) {}
    /// Over adb there is no such message.
    public func pauseVideo(_ isPaused: Bool) {}
    public func openHome() {}
    public func ask(_ request: TaskRequest) {}
    public func ask(_ request: ScreenRequest) {}
    public func ask(_ request: AppRequest) {}
}

public enum WindowSessionEvent: Equatable, Sendable {
    /// The size of the pictures that follow, in pixels.
    case size(CGSize)
    /// The virtual display's id. Another id than before means that the phone made a new, empty one.
    case display(Int)
    /// Pictures arrive. Comes again after `weak` and `reconnecting`.
    case live
    /// Pictures still arrive, but the phone answers late.
    case weak
    /// The phone is silent. The session goes on by itself when it is back.
    case reconnecting
    /// The phone cannot show Mirror Home, and why. The session goes on.
    case noHome(String)
    case task(LinkSession.TaskAnswer)
    /// The helper on the phone is too old for the App Switcher.
    case noTasks
    case screen(LinkSession.ScreenNews)
    /// The helper on the phone is too old for bars drawn by the Mac.
    case noBars
    /// The helper on the phone is too old for quick settings.
    case noQuickSettings
    case app(LinkSession.AppAnswer)
    /// The helper on the phone is too old for Mac Home's app catalog.
    case noApps
    /// Something the user may want to know. The session goes on.
    case note(String)
    /// The user ended the session on the phone. `ended` follows.
    case stoppedOnPhone
    /// The session is over.
    case ended(String)
}

/// What a window tells the user about its session.
enum WindowStatus: Equatable {
    case connecting(AdbDevice.Transport)
    case live
    case weak
    case reconnecting
    /// The session ended. The window waits for the phone to start a new one.
    case lost

    /// Shown over the picture.
    var overlay: String? {
        switch self {
        case .connecting(let transport): "Connecting over \(transport == .usb ? "USB" : "Wi-Fi")..."
        case .live, .weak: nil
        case .reconnecting: "Reconnecting"
        case .lost: "Phone disconnected. Reconnecting..."
        }
    }

    /// Shown in the toolbar above the picture, where it hides nothing.
    var subtitle: String { self == .weak ? "Weak signal" : "" }
}
