import Foundation

extension LinkSession {
    /// Session ids of Mirror start with `4d52`, "MR", so that nobody takes them for another program's.
    static func newID() -> UUID {
        var bytes = UUID().uuid
        bytes.0 = 0x4d
        bytes.1 = 0x52
        return UUID(uuid: bytes)
    }

    public enum Event: Equatable, Sendable {
        /// `resumed` false after the first time means that the phone made a new, empty display.
        case opened(SessionOpened)
        /// One scrcpy device message.
        case device(Data)
        /// How `openHome` went.
        case home(HomeResult)
        /// The picture goes on without sound.
        case soundFailed(LinkFailure)
        /// Comes with each change. A session starts out `good`.
        case quality(Quality)
        /// Always the last event.
        case ended(End)
    }

    /// How well this session reaches the phone. `PhoneLink.state` is about all sessions together.
    public enum Quality: Equatable, Sendable {
        case good
        /// The phone answers late, or the network is slower than the lowest bit rate.
        case weak
        /// The phone is silent. The session goes on when it comes back.
        case lost
    }

    public enum End: Equatable, Sendable {
        case closedOnMac
        case byPhone(EndReason)
        /// The phone did not come back in time.
        case lost
    }

    /// What `PhoneLink` needs to know.
    enum Signal: Equatable, Sendable {
        case health(LinkHealth)
        case starved(Bool)
        case ended
    }
}
