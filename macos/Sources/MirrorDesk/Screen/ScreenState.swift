import MirrorLink
import MirrorRenderer

/// What a window knows about the phone's screen, and what follows from it for the parts that the Mac draws.
struct ScreenState: Equatable {
    /// Nil until the phone has told it.
    private(set) var front: FrontApp?
    private(set) var status: PhoneStatus?
    private(set) var style: PhoneStyle?
    /// The app that was in front here and is open on the phone's own screen now.
    private(set) var away: AppOnPhone?
    private(set) var glance = PictureGlance()
    /// The apps leave space for the bars.
    private(set) var hasBars = false
    /// The app in front hides its screen, and the picture is black.
    private(set) var isHidden = false

    /// The app in front waits for a fingerprint on the phone.
    private(set) var confirms = false

    var isHome: Bool { front?.task == 0 }
    var showsStatusBar: Bool { hasBars && front?.hidesTopBar != true }
    var showsHomeBar: Bool { hasBars && front.map { !$0.hidesBottomBar } ?? false }
    /// Home has nothing to go back to.
    var takesBackSwipes: Bool { front.map { $0.task != 0 } ?? false }

    /// Returns what to ask next.
    mutating func received(_ news: LinkSession.ScreenNews) -> ScreenRequest? {
        switch news {
        case .front(let new):
            let isOther = new.task != front?.task
            // It is back, or the user opened another app here. What was under it as it went is no news.
            if let away, new.task == away.task || new.task != 0 && isOther && front?.task != away.task { self.away = nil }
            front = new
            if isOther { (isHidden, confirms) = (false, false) }
            // The picture may have been black before, and tells nothing new.
            return isOther && glance.isBlack && new.task != 0 ? .checkHidden : nil
        case .status(let new):
            status = new
        case .bars(let answer):
            hasBars = answer.outcome == .done
        case .hidden(let answer):
            // It may be about an app that is gone.
            isHidden = answer.hidden && glance.isBlack && answer.task == front?.task
        case .style(let new):
            style = new
        case .appOnPhone(let app):
            away = app.task == 0 ? nil : app
        case .confirm(let new):
            confirms = new.asks
        case .back, .openedOnPhone, .wallpaper, .field, .caret, .hardKeyboard, .depth, .backTarget, .quickSettings:
            break
        }
        return nil
    }

    mutating func seen(_ new: PictureGlance) -> ScreenRequest? {
        let turnedBlack = new.isBlack && !glance.isBlack
        glance = new
        if !new.isBlack { isHidden = false }
        return turnedBlack && front?.task != 0 ? .checkHidden : nil
    }

    /// The user goes on with something else here.
    mutating func forgetAway() { away = nil }

    /// The helper on the phone is too old for all this.
    mutating func hasNoBars() { hasBars = false }
}
