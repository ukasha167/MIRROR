import Foundation

extension LinkSession {
    public enum Event: Equatable, Sendable {
        /// `resumed` false after the first time means that the phone made a new, empty display.
        case opened(SessionOpened)
        /// One scrcpy device message.
        case device(Data)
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
