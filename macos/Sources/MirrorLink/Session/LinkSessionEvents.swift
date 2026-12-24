import Foundation

extension LinkSession {
    public enum Event: Equatable, Sendable {
        /// `resumed` false after the first time means that the phone made a new, empty display.
        case opened(SessionOpened)
        /// One scrcpy device message.
        case device(Data)
        /// The picture goes on without sound.
        case soundFailed(LinkFailure)
        /// Always the last event.
        case ended(End)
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
