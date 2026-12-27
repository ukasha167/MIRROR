import Foundation

/// What the Mac may ask about the apps on a session's display.
public enum TaskRequest: Equatable, Sendable {
    case list(ListTasks)
    case picture(GetTaskPicture)
    case command(TaskCommand)
}

/// What the Mac may ask about the display itself.
public enum ScreenRequest: Equatable, Sendable {
    case reserveBars(ReserveBars)
    case checkHidden
    case goBack
    case openOnPhone(OpenOnPhone)
    case wallpaper(GetWallpaper)
    case getQuickSettings
    case setQuickSetting(SetQuickSetting)
}

/// What the Mac may ask about installed apps, icons, and launching them for Mac Home.
public enum AppRequest: Equatable, Sendable {
    case list(ListApps)
    case icon(GetAppIcon)
    case launch(LaunchApp)
    case checkUninstall(CheckUninstall)
    case uninstall(UninstallApp)
}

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
        /// An answer to `ask`.
        case task(TaskAnswer)
        /// News about the display or the phone, or an answer to a `ScreenRequest`.
        case screen(ScreenNews)
        /// Answers and updates for installed apps, icons, and launches.
        case app(AppAnswer)
        /// The picture goes on without sound.
        case soundFailed(LinkFailure)
        /// Comes with each change. A session starts out `good`.
        case quality(Quality)
        /// Always the last event.
        case ended(End)
    }

    /// The phone answers a list with one `info` for each app and then `list`, and the others with one
    /// `picture` or `result`.
    public enum TaskAnswer: Equatable, Sendable {
        case info(TaskInfo)
        case list(TaskList)
        case picture(TaskPicture)
        case result(TaskResult)

        /// Nil for every other message.
        init?(_ message: LinkMessage) {
            switch message {
            case .taskInfo(let info): self = .info(info)
            case .taskList(let list): self = .list(list)
            case .taskPicture(let picture): self = .picture(picture)
            case .taskResult(let result): self = .result(result)
            default: return nil
            }
        }
    }

    public enum ScreenNews: Equatable, Sendable {
        case front(FrontApp)
        case status(PhoneStatus)
        case bars(BarsReserved)
        case hidden(HiddenResult)
        case back(BackResult)
        case openedOnPhone(OpenedOnPhone)
        case style(PhoneStyle)
        case appOnPhone(AppOnPhone)
        /// The app in front asks for a fingerprint or a face, and the question is on the phone's own screen.
        case confirm(ConfirmOnPhone)
        case wallpaper(PhoneWallpaper)
        /// The text field that is in use, after each change.
        case field(TextField)
        case caret(TextCaret)
        /// The display has a keyboard that takes `HardKeys`.
        case hardKeyboard(HardKeyboard)
        /// How many screens the app in front has open.
        case depth(AppDepth)
        /// Where the swipe back that has just begun leads.
        case backTarget(BackTarget)
        /// Current state of the phone's quick settings.
        case quickSettings(QuickSettingsState)

        /// Nil for every other message.
        init?(_ message: LinkMessage) {
            switch message {
            case .frontApp(let front): self = .front(front)
            case .phoneStatus(let status): self = .status(status)
            case .barsReserved(let bars): self = .bars(bars)
            case .hiddenResult(let hidden): self = .hidden(hidden)
            case .backResult(let back): self = .back(back)
            case .openedOnPhone(let opened): self = .openedOnPhone(opened)
            case .phoneStyle(let style): self = .style(style)
            case .appOnPhone(let app): self = .appOnPhone(app)
            case .confirmOnPhone(let confirm): self = .confirm(confirm)
            case .phoneWallpaper(let wallpaper): self = .wallpaper(wallpaper)
            case .textField(let field): self = .field(field)
            case .textCaret(let caret): self = .caret(caret)
            case .hardKeyboard(let keyboard): self = .hardKeyboard(keyboard)
            case .appDepth(let depth): self = .depth(depth)
            case .backTarget(let target): self = .backTarget(target)
            case .quickSettingsState(let state): self = .quickSettings(state)
            default: return nil
            }
        }
    }

    public enum AppAnswer: Equatable, Sendable {
        case entry(AppEntry)
        case list(AppList)
        case changed
        case icon(AppIcon)
        case launched(LaunchResult)
        /// Also the answer to a check.
        case uninstalled(UninstallResult)

        /// Nil for every other message.
        init?(_ message: LinkMessage) {
            switch message {
            case .appEntry(let entry): self = .entry(entry)
            case .appList(let list): self = .list(list)
            case .appsChanged: self = .changed
            case .appIcon(let icon): self = .icon(icon)
            case .launchResult(let result): self = .launched(result)
            case .uninstallResult(let result): self = .uninstalled(result)
            default: return nil
            }
        }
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
