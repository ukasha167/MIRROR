// Generated from protocol/link.json by protocol/generate.py. Do not edit.

import Foundation

public enum LinkVersion {
    public static let major: UInt8 = 1
    public static let minor: UInt8 = 22
}

/// The largest payload in bytes.
public enum LinkLimit {
    public static let beforeWelcome = 4096

    public static func open(_ channel: Channel) -> Int {
        switch channel {
        case .control: 1048576
        case .video: 8388608
        case .audio: 65536
        case .files: 4198400
        }
    }
}

/// The side that sends a message.
public enum LinkSide: Sendable {
    case mac, phone
}

public enum Channel: UInt8, CaseIterable, Sendable {
    case control = 1
    case video = 2
    case audio = 3
    case files = 4
}

public enum VideoCodec: UInt8, CaseIterable, Sendable {
    case h264 = 1
    case h265 = 2
}

public enum AudioCodec: UInt8, CaseIterable, Sendable {
    case none = 0
    case pcm = 1
    case opus = 2
}

public enum ErrorCode: UInt8, CaseIterable, Sendable {
    case unsupportedVersion = 1
    case malformedMessage = 2
    case messageTooLarge = 3
    case unexpectedMessage = 4
    case unknownSession = 5
    case tooManySessions = 6
    case displayFailed = 7
    case encoderFailed = 8
    case helperStopping = 9
}

public enum EndReason: UInt8, CaseIterable, Sendable {
    case closedByMac = 1
    case macSilent = 2
    case stoppedOnPhone = 3
    case displayLost = 4
    case helperStopping = 5
}

public enum HomeOutcome: UInt8, CaseIterable, Sendable {
    case opened = 1
    case notInstalled = 2
    case failed = 3
}

public enum TaskAction: UInt8, CaseIterable, Sendable {
    case bringToFront = 1
    case end = 2
}

public enum TaskOutcome: UInt8, CaseIterable, Sendable {
    case done = 1
    case notOnDisplay = 2
    case notSupported = 3
    case failed = 4
}

public enum TouchpadAction: UInt8, CaseIterable, Sendable {
    case begin = 0
    case end = 1
    case move = 2
    case stop = 3
}

public enum TextAction: UInt8, CaseIterable, Sendable {
    case insert = 0
    case mark = 1
    case unmark = 2
}

public enum TextKind: UInt8, CaseIterable, Sendable {
    case none = 0
    case text = 1
    case password = 2
}

public enum FileOutcome: UInt8, CaseIterable, Sendable {
    case done = 1
    case badName = 2
    case noSpace = 3
    case badBlock = 4
    case failed = 5
}

public enum DragStep: UInt8, CaseIterable, Sendable {
    case ready = 1
    case started = 2
    case accepted = 3
    case refused = 4
    case failed = 5
}

public enum QuickControl: UInt8, CaseIterable, Sendable {
    case wifi = 1
    case bluetooth = 2
    case doNotDisturb = 3
    case flashlight = 4
    case brightness = 5
    case volume = 6
}

public enum NotificationKind: UInt8, CaseIterable, Sendable {
    case alert = 1
    case call = 2
    case liveUpdate = 3
    case ongoingCall = 4
}

public enum MediaAction: UInt8, CaseIterable, Sendable {
    case play = 1
    case pause = 2
    case toggle = 3
    case next = 4
    case previous = 5
}

public enum CallAction: UInt8, CaseIterable, Sendable {
    case decline = 1
    case silence = 2
}

public enum CallPhase: UInt8, CaseIterable, Sendable {
    case connecting = 1
    case talking = 2
    case ended = 3
    case failed = 4
}

public enum LinkMessageType: UInt16, CaseIterable, Sendable {
    case hello = 1
    case welcome = 2
    case failure = 3
    case ping = 4
    case pong = 5
    case openSession = 16
    case sessionOpened = 17
    case closeSession = 18
    case sessionEnded = 19
    case setBitRate = 20
    case requestKeyFrame = 21
    case setVideoPaused = 22
    case scrcpyControl = 23
    case scrcpyDevice = 24
    case linkReport = 25
    case openHome = 26
    case homeResult = 27
    case resizeDisplay = 28
    case phoneScreen = 29
    case videoConfig = 32
    case videoFrame = 33
    case audioConfig = 48
    case audioPacket = 49
    case listTasks = 64
    case taskInfo = 65
    case taskList = 66
    case getTaskPicture = 67
    case taskPicture = 68
    case taskCommand = 69
    case taskResult = 70
    case frontApp = 71
    case reserveBars = 72
    case barsReserved = 73
    case checkHidden = 74
    case hiddenResult = 75
    case goBack = 76
    case backResult = 77
    case openOnPhone = 78
    case openedOnPhone = 79
    case phoneStatus = 80
    case phoneStyle = 81
    case appOnPhone = 82
    case listApps = 83
    case appEntry = 84
    case appList = 85
    case appsChanged = 86
    case getAppIcon = 87
    case appIcon = 88
    case launchApp = 89
    case launchResult = 90
    case getWallpaper = 91
    case phoneWallpaper = 92
    case checkUninstall = 93
    case uninstallApp = 94
    case uninstallResult = 95
    case confirmOnPhone = 96
    case touchpadScroll = 97
    case touchPair = 98
    case editText = 99
    case pressKey = 100
    case textField = 101
    case textCaret = 102
    case hardKeyboard = 103
    case hardKeys = 104
    case backGesture = 105
    case appDepth = 106
    case backTarget = 107
    case shareFile = 108
    case prepareDrag = 109
    case dragState = 110
    case wantFile = 111
    case fileUnavailable = 112
    case phoneDrag = 113
    case phoneItem = 114
    case phoneDragTaken = 115
    case listRecents = 116
    case recentFile = 117
    case recentList = 118
    case getThumbnail = 119
    case thumbnail = 120
    case watchClipboard = 121
    case setClipboard = 122
    case phoneClipboard = 123
    case showProgress = 124
    case showSaved = 125
    case showDownloads = 126
    case getQuickSettings = 145
    case quickSettingsState = 146
    case setQuickSetting = 147
    case watchContinuity = 148
    case phoneNotification = 149
    case notificationRemoved = 150
    case notificationReply = 151
    case notificationAction = 152
    case dismissNotification = 153
    case openNotification = 154
    case nowPlaying = 155
    case mediaCommand = 156
    case callCommand = 157
    case answerCall = 158
    case hangUpCall = 159
    case callState = 160
    case callerVoice = 161
    case macVoice = 162
    case seekMedia = 163
    case aboutMac = 164
    case phoneGives = 165
    case phoneForgets = 166
    case openTransfer = 128
    case transferOpened = 129
    case offerFile = 130
    case fileHeld = 131
    case fileBlock = 132
    case blockSaved = 133
    case finishFile = 134
    case makeFolder = 135
    case fileResult = 136
    case finishTransfer = 137
    case transferFinished = 138
    case dropTransfer = 139
    case openShared = 140
    case fetchFile = 141
    case fetchStarted = 142
    case fetchData = 143
    case fetchEnded = 144

    /// The minor version that added it. Above 0, an older reader may skip it.
    public var since: UInt8 {
        switch self {
        case .openHome: 1
        case .homeResult: 1
        case .resizeDisplay: 3
        case .phoneScreen: 3
        case .listTasks: 2
        case .taskInfo: 2
        case .taskList: 2
        case .getTaskPicture: 2
        case .taskPicture: 2
        case .taskCommand: 2
        case .taskResult: 2
        case .frontApp: 4
        case .reserveBars: 4
        case .barsReserved: 4
        case .checkHidden: 4
        case .hiddenResult: 4
        case .goBack: 4
        case .backResult: 4
        case .openOnPhone: 4
        case .openedOnPhone: 4
        case .phoneStatus: 4
        case .phoneStyle: 4
        case .appOnPhone: 4
        case .listApps: 5
        case .appEntry: 5
        case .appList: 5
        case .appsChanged: 5
        case .getAppIcon: 5
        case .appIcon: 5
        case .launchApp: 5
        case .launchResult: 5
        case .getWallpaper: 6
        case .phoneWallpaper: 6
        case .checkUninstall: 7
        case .uninstallApp: 7
        case .uninstallResult: 7
        case .confirmOnPhone: 8
        case .touchpadScroll: 9
        case .touchPair: 10
        case .editText: 11
        case .pressKey: 11
        case .textField: 11
        case .textCaret: 11
        case .hardKeyboard: 12
        case .hardKeys: 12
        case .backGesture: 13
        case .appDepth: 13
        case .backTarget: 13
        case .shareFile: 15
        case .prepareDrag: 15
        case .dragState: 15
        case .wantFile: 15
        case .fileUnavailable: 15
        case .phoneDrag: 15
        case .phoneItem: 15
        case .phoneDragTaken: 15
        case .listRecents: 15
        case .recentFile: 15
        case .recentList: 15
        case .getThumbnail: 15
        case .thumbnail: 15
        case .watchClipboard: 15
        case .setClipboard: 15
        case .phoneClipboard: 15
        case .showProgress: 15
        case .showSaved: 15
        case .showDownloads: 16
        case .getQuickSettings: 17
        case .quickSettingsState: 17
        case .setQuickSetting: 17
        case .watchContinuity: 18
        case .phoneNotification: 18
        case .notificationRemoved: 18
        case .notificationReply: 18
        case .notificationAction: 18
        case .dismissNotification: 18
        case .openNotification: 18
        case .nowPlaying: 18
        case .mediaCommand: 18
        case .callCommand: 18
        case .answerCall: 19
        case .hangUpCall: 19
        case .callState: 19
        case .callerVoice: 19
        case .macVoice: 19
        case .seekMedia: 21
        case .aboutMac: 22
        case .phoneGives: 22
        case .phoneForgets: 22
        case .openTransfer: 14
        case .transferOpened: 14
        case .offerFile: 14
        case .fileHeld: 14
        case .fileBlock: 14
        case .blockSaved: 14
        case .finishFile: 14
        case .makeFolder: 14
        case .fileResult: 14
        case .finishTransfer: 14
        case .transferFinished: 14
        case .dropTransfer: 14
        case .openShared: 15
        case .fetchFile: 15
        case .fetchStarted: 15
        case .fetchData: 15
        case .fetchEnded: 15
        default: 0
        }
    }

    public var sender: LinkSide {
        switch self {
        case .hello: .mac
        case .welcome: .phone
        case .failure: .phone
        case .ping: .mac
        case .pong: .phone
        case .openSession: .mac
        case .sessionOpened: .phone
        case .closeSession: .mac
        case .sessionEnded: .phone
        case .setBitRate: .mac
        case .requestKeyFrame: .mac
        case .setVideoPaused: .mac
        case .scrcpyControl: .mac
        case .scrcpyDevice: .phone
        case .linkReport: .phone
        case .openHome: .mac
        case .homeResult: .phone
        case .resizeDisplay: .mac
        case .phoneScreen: .phone
        case .videoConfig: .phone
        case .videoFrame: .phone
        case .audioConfig: .phone
        case .audioPacket: .phone
        case .listTasks: .mac
        case .taskInfo: .phone
        case .taskList: .phone
        case .getTaskPicture: .mac
        case .taskPicture: .phone
        case .taskCommand: .mac
        case .taskResult: .phone
        case .frontApp: .phone
        case .reserveBars: .mac
        case .barsReserved: .phone
        case .checkHidden: .mac
        case .hiddenResult: .phone
        case .goBack: .mac
        case .backResult: .phone
        case .openOnPhone: .mac
        case .openedOnPhone: .phone
        case .phoneStatus: .phone
        case .phoneStyle: .phone
        case .appOnPhone: .phone
        case .listApps: .mac
        case .appEntry: .phone
        case .appList: .phone
        case .appsChanged: .phone
        case .getAppIcon: .mac
        case .appIcon: .phone
        case .launchApp: .mac
        case .launchResult: .phone
        case .getWallpaper: .mac
        case .phoneWallpaper: .phone
        case .checkUninstall: .mac
        case .uninstallApp: .mac
        case .uninstallResult: .phone
        case .confirmOnPhone: .phone
        case .touchpadScroll: .mac
        case .touchPair: .mac
        case .editText: .mac
        case .pressKey: .mac
        case .textField: .phone
        case .textCaret: .phone
        case .hardKeyboard: .phone
        case .hardKeys: .mac
        case .backGesture: .mac
        case .appDepth: .phone
        case .backTarget: .phone
        case .shareFile: .mac
        case .prepareDrag: .mac
        case .dragState: .phone
        case .wantFile: .phone
        case .fileUnavailable: .mac
        case .phoneDrag: .phone
        case .phoneItem: .phone
        case .phoneDragTaken: .phone
        case .listRecents: .mac
        case .recentFile: .phone
        case .recentList: .phone
        case .getThumbnail: .mac
        case .thumbnail: .phone
        case .watchClipboard: .mac
        case .setClipboard: .mac
        case .phoneClipboard: .phone
        case .showProgress: .mac
        case .showSaved: .mac
        case .showDownloads: .mac
        case .getQuickSettings: .mac
        case .quickSettingsState: .phone
        case .setQuickSetting: .mac
        case .watchContinuity: .mac
        case .phoneNotification: .phone
        case .notificationRemoved: .phone
        case .notificationReply: .mac
        case .notificationAction: .mac
        case .dismissNotification: .mac
        case .openNotification: .mac
        case .nowPlaying: .phone
        case .mediaCommand: .mac
        case .callCommand: .mac
        case .answerCall: .mac
        case .hangUpCall: .mac
        case .callState: .phone
        case .callerVoice: .phone
        case .macVoice: .mac
        case .seekMedia: .mac
        case .aboutMac: .mac
        case .phoneGives: .phone
        case .phoneForgets: .phone
        case .openTransfer: .mac
        case .transferOpened: .phone
        case .offerFile: .mac
        case .fileHeld: .phone
        case .fileBlock: .mac
        case .blockSaved: .phone
        case .finishFile: .mac
        case .makeFolder: .mac
        case .fileResult: .phone
        case .finishTransfer: .mac
        case .transferFinished: .phone
        case .dropTransfer: .mac
        case .openShared: .mac
        case .fetchFile: .mac
        case .fetchStarted: .phone
        case .fetchData: .phone
        case .fetchEnded: .phone
        }
    }

    /// Nil for a message that travels on every channel.
    public var channel: Channel? {
        switch self {
        case .hello: nil
        case .welcome: nil
        case .failure: nil
        case .ping: .control
        case .pong: .control
        case .openSession: .control
        case .sessionOpened: .control
        case .closeSession: .control
        case .sessionEnded: .control
        case .setBitRate: .control
        case .requestKeyFrame: .control
        case .setVideoPaused: .control
        case .scrcpyControl: .control
        case .scrcpyDevice: .control
        case .linkReport: .control
        case .openHome: .control
        case .homeResult: .control
        case .resizeDisplay: .control
        case .phoneScreen: .control
        case .videoConfig: .video
        case .videoFrame: .video
        case .audioConfig: .audio
        case .audioPacket: .audio
        case .listTasks: .control
        case .taskInfo: .control
        case .taskList: .control
        case .getTaskPicture: .control
        case .taskPicture: .control
        case .taskCommand: .control
        case .taskResult: .control
        case .frontApp: .control
        case .reserveBars: .control
        case .barsReserved: .control
        case .checkHidden: .control
        case .hiddenResult: .control
        case .goBack: .control
        case .backResult: .control
        case .openOnPhone: .control
        case .openedOnPhone: .control
        case .phoneStatus: .control
        case .phoneStyle: .control
        case .appOnPhone: .control
        case .listApps: .control
        case .appEntry: .control
        case .appList: .control
        case .appsChanged: .control
        case .getAppIcon: .control
        case .appIcon: .control
        case .launchApp: .control
        case .launchResult: .control
        case .getWallpaper: .control
        case .phoneWallpaper: .control
        case .checkUninstall: .control
        case .uninstallApp: .control
        case .uninstallResult: .control
        case .confirmOnPhone: .control
        case .touchpadScroll: .control
        case .touchPair: .control
        case .editText: .control
        case .pressKey: .control
        case .textField: .control
        case .textCaret: .control
        case .hardKeyboard: .control
        case .hardKeys: .control
        case .backGesture: .control
        case .appDepth: .control
        case .backTarget: .control
        case .shareFile: .control
        case .prepareDrag: .control
        case .dragState: .control
        case .wantFile: .control
        case .fileUnavailable: .control
        case .phoneDrag: .control
        case .phoneItem: .control
        case .phoneDragTaken: .control
        case .listRecents: .control
        case .recentFile: .control
        case .recentList: .control
        case .getThumbnail: .control
        case .thumbnail: .control
        case .watchClipboard: .control
        case .setClipboard: .control
        case .phoneClipboard: .control
        case .showProgress: .control
        case .showSaved: .control
        case .showDownloads: .control
        case .getQuickSettings: .control
        case .quickSettingsState: .control
        case .setQuickSetting: .control
        case .watchContinuity: .control
        case .phoneNotification: .control
        case .notificationRemoved: .control
        case .notificationReply: .control
        case .notificationAction: .control
        case .dismissNotification: .control
        case .openNotification: .control
        case .nowPlaying: .control
        case .mediaCommand: .control
        case .callCommand: .control
        case .answerCall: .control
        case .hangUpCall: .control
        case .callState: .control
        case .callerVoice: .control
        case .macVoice: .control
        case .seekMedia: .control
        case .aboutMac: .control
        case .phoneGives: .control
        case .phoneForgets: .control
        case .openTransfer: .files
        case .transferOpened: .files
        case .offerFile: .files
        case .fileHeld: .files
        case .fileBlock: .files
        case .blockSaved: .files
        case .finishFile: .files
        case .makeFolder: .files
        case .fileResult: .files
        case .finishTransfer: .files
        case .transferFinished: .files
        case .dropTransfer: .files
        case .openShared: .files
        case .fetchFile: .files
        case .fetchStarted: .files
        case .fetchData: .files
        case .fetchEnded: .files
        }
    }
}

public enum LinkMessage: Sendable, Equatable {
    case hello(Hello)
    case welcome(Welcome)
    case failure(Failure)
    case ping(Ping)
    case pong(Pong)
    case openSession(OpenSession)
    case sessionOpened(SessionOpened)
    case closeSession(CloseSession)
    case sessionEnded(SessionEnded)
    case setBitRate(SetBitRate)
    case requestKeyFrame(RequestKeyFrame)
    case setVideoPaused(SetVideoPaused)
    case scrcpyControl(ScrcpyControl)
    case scrcpyDevice(ScrcpyDevice)
    case linkReport(LinkReport)
    case openHome(OpenHome)
    case homeResult(HomeResult)
    case resizeDisplay(ResizeDisplay)
    case phoneScreen(PhoneScreen)
    case videoConfig(VideoConfig)
    case videoFrame(VideoFrame)
    case audioConfig(AudioConfig)
    case audioPacket(AudioPacket)
    case listTasks(ListTasks)
    case taskInfo(TaskInfo)
    case taskList(TaskList)
    case getTaskPicture(GetTaskPicture)
    case taskPicture(TaskPicture)
    case taskCommand(TaskCommand)
    case taskResult(TaskResult)
    case frontApp(FrontApp)
    case reserveBars(ReserveBars)
    case barsReserved(BarsReserved)
    case checkHidden(CheckHidden)
    case hiddenResult(HiddenResult)
    case goBack(GoBack)
    case backResult(BackResult)
    case openOnPhone(OpenOnPhone)
    case openedOnPhone(OpenedOnPhone)
    case phoneStatus(PhoneStatus)
    case phoneStyle(PhoneStyle)
    case appOnPhone(AppOnPhone)
    case listApps(ListApps)
    case appEntry(AppEntry)
    case appList(AppList)
    case appsChanged(AppsChanged)
    case getAppIcon(GetAppIcon)
    case appIcon(AppIcon)
    case launchApp(LaunchApp)
    case launchResult(LaunchResult)
    case getWallpaper(GetWallpaper)
    case phoneWallpaper(PhoneWallpaper)
    case checkUninstall(CheckUninstall)
    case uninstallApp(UninstallApp)
    case uninstallResult(UninstallResult)
    case confirmOnPhone(ConfirmOnPhone)
    case touchpadScroll(TouchpadScroll)
    case touchPair(TouchPair)
    case editText(EditText)
    case pressKey(PressKey)
    case textField(TextField)
    case textCaret(TextCaret)
    case hardKeyboard(HardKeyboard)
    case hardKeys(HardKeys)
    case backGesture(BackGesture)
    case appDepth(AppDepth)
    case backTarget(BackTarget)
    case shareFile(ShareFile)
    case prepareDrag(PrepareDrag)
    case dragState(DragState)
    case wantFile(WantFile)
    case fileUnavailable(FileUnavailable)
    case phoneDrag(PhoneDrag)
    case phoneItem(PhoneItem)
    case phoneDragTaken(PhoneDragTaken)
    case listRecents(ListRecents)
    case recentFile(RecentFile)
    case recentList(RecentList)
    case getThumbnail(GetThumbnail)
    case thumbnail(Thumbnail)
    case watchClipboard(WatchClipboard)
    case setClipboard(SetClipboard)
    case phoneClipboard(PhoneClipboard)
    case showProgress(ShowProgress)
    case showSaved(ShowSaved)
    case showDownloads(ShowDownloads)
    case getQuickSettings(GetQuickSettings)
    case quickSettingsState(QuickSettingsState)
    case setQuickSetting(SetQuickSetting)
    case watchContinuity(WatchContinuity)
    case phoneNotification(PhoneNotification)
    case notificationRemoved(NotificationRemoved)
    case notificationReply(NotificationReply)
    case notificationAction(NotificationAction)
    case dismissNotification(DismissNotification)
    case openNotification(OpenNotification)
    case nowPlaying(NowPlaying)
    case mediaCommand(MediaCommand)
    case callCommand(CallCommand)
    case answerCall(AnswerCall)
    case hangUpCall(HangUpCall)
    case callState(CallState)
    case callerVoice(CallerVoice)
    case macVoice(MacVoice)
    case seekMedia(SeekMedia)
    case aboutMac(AboutMac)
    case phoneGives(PhoneGives)
    case phoneForgets(PhoneForgets)
    case openTransfer(OpenTransfer)
    case transferOpened(TransferOpened)
    case offerFile(OfferFile)
    case fileHeld(FileHeld)
    case fileBlock(FileBlock)
    case blockSaved(BlockSaved)
    case finishFile(FinishFile)
    case makeFolder(MakeFolder)
    case fileResult(FileResult)
    case finishTransfer(FinishTransfer)
    case transferFinished(TransferFinished)
    case dropTransfer(DropTransfer)
    case openShared(OpenShared)
    case fetchFile(FetchFile)
    case fetchStarted(FetchStarted)
    case fetchData(FetchData)
    case fetchEnded(FetchEnded)

    public init(_ type: LinkMessageType, from reader: inout PayloadReader) throws(LinkError) {
        switch type {
        case .hello: self = .hello(try Hello(from: &reader))
        case .welcome: self = .welcome(try Welcome(from: &reader))
        case .failure: self = .failure(try Failure(from: &reader))
        case .ping: self = .ping(try Ping(from: &reader))
        case .pong: self = .pong(try Pong(from: &reader))
        case .openSession: self = .openSession(try OpenSession(from: &reader))
        case .sessionOpened: self = .sessionOpened(try SessionOpened(from: &reader))
        case .closeSession: self = .closeSession(try CloseSession(from: &reader))
        case .sessionEnded: self = .sessionEnded(try SessionEnded(from: &reader))
        case .setBitRate: self = .setBitRate(try SetBitRate(from: &reader))
        case .requestKeyFrame: self = .requestKeyFrame(RequestKeyFrame(from: &reader))
        case .setVideoPaused: self = .setVideoPaused(try SetVideoPaused(from: &reader))
        case .scrcpyControl: self = .scrcpyControl(try ScrcpyControl(from: &reader))
        case .scrcpyDevice: self = .scrcpyDevice(try ScrcpyDevice(from: &reader))
        case .linkReport: self = .linkReport(try LinkReport(from: &reader))
        case .openHome: self = .openHome(OpenHome(from: &reader))
        case .homeResult: self = .homeResult(try HomeResult(from: &reader))
        case .resizeDisplay: self = .resizeDisplay(try ResizeDisplay(from: &reader))
        case .phoneScreen: self = .phoneScreen(try PhoneScreen(from: &reader))
        case .videoConfig: self = .videoConfig(try VideoConfig(from: &reader))
        case .videoFrame: self = .videoFrame(try VideoFrame(from: &reader))
        case .audioConfig: self = .audioConfig(try AudioConfig(from: &reader))
        case .audioPacket: self = .audioPacket(try AudioPacket(from: &reader))
        case .listTasks: self = .listTasks(try ListTasks(from: &reader))
        case .taskInfo: self = .taskInfo(try TaskInfo(from: &reader))
        case .taskList: self = .taskList(try TaskList(from: &reader))
        case .getTaskPicture: self = .getTaskPicture(try GetTaskPicture(from: &reader))
        case .taskPicture: self = .taskPicture(try TaskPicture(from: &reader))
        case .taskCommand: self = .taskCommand(try TaskCommand(from: &reader))
        case .taskResult: self = .taskResult(try TaskResult(from: &reader))
        case .frontApp: self = .frontApp(try FrontApp(from: &reader))
        case .reserveBars: self = .reserveBars(try ReserveBars(from: &reader))
        case .barsReserved: self = .barsReserved(try BarsReserved(from: &reader))
        case .checkHidden: self = .checkHidden(CheckHidden(from: &reader))
        case .hiddenResult: self = .hiddenResult(try HiddenResult(from: &reader))
        case .goBack: self = .goBack(GoBack(from: &reader))
        case .backResult: self = .backResult(try BackResult(from: &reader))
        case .openOnPhone: self = .openOnPhone(try OpenOnPhone(from: &reader))
        case .openedOnPhone: self = .openedOnPhone(try OpenedOnPhone(from: &reader))
        case .phoneStatus: self = .phoneStatus(try PhoneStatus(from: &reader))
        case .phoneStyle: self = .phoneStyle(try PhoneStyle(from: &reader))
        case .appOnPhone: self = .appOnPhone(try AppOnPhone(from: &reader))
        case .listApps: self = .listApps(try ListApps(from: &reader))
        case .appEntry: self = .appEntry(try AppEntry(from: &reader))
        case .appList: self = .appList(try AppList(from: &reader))
        case .appsChanged: self = .appsChanged(AppsChanged(from: &reader))
        case .getAppIcon: self = .getAppIcon(try GetAppIcon(from: &reader))
        case .appIcon: self = .appIcon(try AppIcon(from: &reader))
        case .launchApp: self = .launchApp(try LaunchApp(from: &reader))
        case .launchResult: self = .launchResult(try LaunchResult(from: &reader))
        case .getWallpaper: self = .getWallpaper(try GetWallpaper(from: &reader))
        case .phoneWallpaper: self = .phoneWallpaper(try PhoneWallpaper(from: &reader))
        case .checkUninstall: self = .checkUninstall(try CheckUninstall(from: &reader))
        case .uninstallApp: self = .uninstallApp(try UninstallApp(from: &reader))
        case .uninstallResult: self = .uninstallResult(try UninstallResult(from: &reader))
        case .confirmOnPhone: self = .confirmOnPhone(try ConfirmOnPhone(from: &reader))
        case .touchpadScroll: self = .touchpadScroll(try TouchpadScroll(from: &reader))
        case .touchPair: self = .touchPair(try TouchPair(from: &reader))
        case .editText: self = .editText(try EditText(from: &reader))
        case .pressKey: self = .pressKey(try PressKey(from: &reader))
        case .textField: self = .textField(try TextField(from: &reader))
        case .textCaret: self = .textCaret(try TextCaret(from: &reader))
        case .hardKeyboard: self = .hardKeyboard(try HardKeyboard(from: &reader))
        case .hardKeys: self = .hardKeys(try HardKeys(from: &reader))
        case .backGesture: self = .backGesture(try BackGesture(from: &reader))
        case .appDepth: self = .appDepth(try AppDepth(from: &reader))
        case .backTarget: self = .backTarget(try BackTarget(from: &reader))
        case .shareFile: self = .shareFile(try ShareFile(from: &reader))
        case .prepareDrag: self = .prepareDrag(try PrepareDrag(from: &reader))
        case .dragState: self = .dragState(try DragState(from: &reader))
        case .wantFile: self = .wantFile(try WantFile(from: &reader))
        case .fileUnavailable: self = .fileUnavailable(try FileUnavailable(from: &reader))
        case .phoneDrag: self = .phoneDrag(try PhoneDrag(from: &reader))
        case .phoneItem: self = .phoneItem(try PhoneItem(from: &reader))
        case .phoneDragTaken: self = .phoneDragTaken(try PhoneDragTaken(from: &reader))
        case .listRecents: self = .listRecents(try ListRecents(from: &reader))
        case .recentFile: self = .recentFile(try RecentFile(from: &reader))
        case .recentList: self = .recentList(try RecentList(from: &reader))
        case .getThumbnail: self = .getThumbnail(try GetThumbnail(from: &reader))
        case .thumbnail: self = .thumbnail(try Thumbnail(from: &reader))
        case .watchClipboard: self = .watchClipboard(try WatchClipboard(from: &reader))
        case .setClipboard: self = .setClipboard(try SetClipboard(from: &reader))
        case .phoneClipboard: self = .phoneClipboard(try PhoneClipboard(from: &reader))
        case .showProgress: self = .showProgress(try ShowProgress(from: &reader))
        case .showSaved: self = .showSaved(try ShowSaved(from: &reader))
        case .showDownloads: self = .showDownloads(try ShowDownloads(from: &reader))
        case .getQuickSettings: self = .getQuickSettings(GetQuickSettings(from: &reader))
        case .quickSettingsState: self = .quickSettingsState(try QuickSettingsState(from: &reader))
        case .setQuickSetting: self = .setQuickSetting(try SetQuickSetting(from: &reader))
        case .watchContinuity: self = .watchContinuity(try WatchContinuity(from: &reader))
        case .phoneNotification: self = .phoneNotification(try PhoneNotification(from: &reader))
        case .notificationRemoved: self = .notificationRemoved(try NotificationRemoved(from: &reader))
        case .notificationReply: self = .notificationReply(try NotificationReply(from: &reader))
        case .notificationAction: self = .notificationAction(try NotificationAction(from: &reader))
        case .dismissNotification: self = .dismissNotification(try DismissNotification(from: &reader))
        case .openNotification: self = .openNotification(try OpenNotification(from: &reader))
        case .nowPlaying: self = .nowPlaying(try NowPlaying(from: &reader))
        case .mediaCommand: self = .mediaCommand(try MediaCommand(from: &reader))
        case .callCommand: self = .callCommand(try CallCommand(from: &reader))
        case .answerCall: self = .answerCall(try AnswerCall(from: &reader))
        case .hangUpCall: self = .hangUpCall(try HangUpCall(from: &reader))
        case .callState: self = .callState(try CallState(from: &reader))
        case .callerVoice: self = .callerVoice(try CallerVoice(from: &reader))
        case .macVoice: self = .macVoice(try MacVoice(from: &reader))
        case .seekMedia: self = .seekMedia(try SeekMedia(from: &reader))
        case .aboutMac: self = .aboutMac(try AboutMac(from: &reader))
        case .phoneGives: self = .phoneGives(try PhoneGives(from: &reader))
        case .phoneForgets: self = .phoneForgets(PhoneForgets(from: &reader))
        case .openTransfer: self = .openTransfer(try OpenTransfer(from: &reader))
        case .transferOpened: self = .transferOpened(try TransferOpened(from: &reader))
        case .offerFile: self = .offerFile(try OfferFile(from: &reader))
        case .fileHeld: self = .fileHeld(try FileHeld(from: &reader))
        case .fileBlock: self = .fileBlock(try FileBlock(from: &reader))
        case .blockSaved: self = .blockSaved(try BlockSaved(from: &reader))
        case .finishFile: self = .finishFile(try FinishFile(from: &reader))
        case .makeFolder: self = .makeFolder(try MakeFolder(from: &reader))
        case .fileResult: self = .fileResult(try FileResult(from: &reader))
        case .finishTransfer: self = .finishTransfer(try FinishTransfer(from: &reader))
        case .transferFinished: self = .transferFinished(try TransferFinished(from: &reader))
        case .dropTransfer: self = .dropTransfer(DropTransfer(from: &reader))
        case .openShared: self = .openShared(try OpenShared(from: &reader))
        case .fetchFile: self = .fetchFile(try FetchFile(from: &reader))
        case .fetchStarted: self = .fetchStarted(try FetchStarted(from: &reader))
        case .fetchData: self = .fetchData(try FetchData(from: &reader))
        case .fetchEnded: self = .fetchEnded(try FetchEnded(from: &reader))
        }
    }

    public var payload: any LinkPayload {
        switch self {
        case .hello(let payload): payload
        case .welcome(let payload): payload
        case .failure(let payload): payload
        case .ping(let payload): payload
        case .pong(let payload): payload
        case .openSession(let payload): payload
        case .sessionOpened(let payload): payload
        case .closeSession(let payload): payload
        case .sessionEnded(let payload): payload
        case .setBitRate(let payload): payload
        case .requestKeyFrame(let payload): payload
        case .setVideoPaused(let payload): payload
        case .scrcpyControl(let payload): payload
        case .scrcpyDevice(let payload): payload
        case .linkReport(let payload): payload
        case .openHome(let payload): payload
        case .homeResult(let payload): payload
        case .resizeDisplay(let payload): payload
        case .phoneScreen(let payload): payload
        case .videoConfig(let payload): payload
        case .videoFrame(let payload): payload
        case .audioConfig(let payload): payload
        case .audioPacket(let payload): payload
        case .listTasks(let payload): payload
        case .taskInfo(let payload): payload
        case .taskList(let payload): payload
        case .getTaskPicture(let payload): payload
        case .taskPicture(let payload): payload
        case .taskCommand(let payload): payload
        case .taskResult(let payload): payload
        case .frontApp(let payload): payload
        case .reserveBars(let payload): payload
        case .barsReserved(let payload): payload
        case .checkHidden(let payload): payload
        case .hiddenResult(let payload): payload
        case .goBack(let payload): payload
        case .backResult(let payload): payload
        case .openOnPhone(let payload): payload
        case .openedOnPhone(let payload): payload
        case .phoneStatus(let payload): payload
        case .phoneStyle(let payload): payload
        case .appOnPhone(let payload): payload
        case .listApps(let payload): payload
        case .appEntry(let payload): payload
        case .appList(let payload): payload
        case .appsChanged(let payload): payload
        case .getAppIcon(let payload): payload
        case .appIcon(let payload): payload
        case .launchApp(let payload): payload
        case .launchResult(let payload): payload
        case .getWallpaper(let payload): payload
        case .phoneWallpaper(let payload): payload
        case .checkUninstall(let payload): payload
        case .uninstallApp(let payload): payload
        case .uninstallResult(let payload): payload
        case .confirmOnPhone(let payload): payload
        case .touchpadScroll(let payload): payload
        case .touchPair(let payload): payload
        case .editText(let payload): payload
        case .pressKey(let payload): payload
        case .textField(let payload): payload
        case .textCaret(let payload): payload
        case .hardKeyboard(let payload): payload
        case .hardKeys(let payload): payload
        case .backGesture(let payload): payload
        case .appDepth(let payload): payload
        case .backTarget(let payload): payload
        case .shareFile(let payload): payload
        case .prepareDrag(let payload): payload
        case .dragState(let payload): payload
        case .wantFile(let payload): payload
        case .fileUnavailable(let payload): payload
        case .phoneDrag(let payload): payload
        case .phoneItem(let payload): payload
        case .phoneDragTaken(let payload): payload
        case .listRecents(let payload): payload
        case .recentFile(let payload): payload
        case .recentList(let payload): payload
        case .getThumbnail(let payload): payload
        case .thumbnail(let payload): payload
        case .watchClipboard(let payload): payload
        case .setClipboard(let payload): payload
        case .phoneClipboard(let payload): payload
        case .showProgress(let payload): payload
        case .showSaved(let payload): payload
        case .showDownloads(let payload): payload
        case .getQuickSettings(let payload): payload
        case .quickSettingsState(let payload): payload
        case .setQuickSetting(let payload): payload
        case .watchContinuity(let payload): payload
        case .phoneNotification(let payload): payload
        case .notificationRemoved(let payload): payload
        case .notificationReply(let payload): payload
        case .notificationAction(let payload): payload
        case .dismissNotification(let payload): payload
        case .openNotification(let payload): payload
        case .nowPlaying(let payload): payload
        case .mediaCommand(let payload): payload
        case .callCommand(let payload): payload
        case .answerCall(let payload): payload
        case .hangUpCall(let payload): payload
        case .callState(let payload): payload
        case .callerVoice(let payload): payload
        case .macVoice(let payload): payload
        case .seekMedia(let payload): payload
        case .aboutMac(let payload): payload
        case .phoneGives(let payload): payload
        case .phoneForgets(let payload): payload
        case .openTransfer(let payload): payload
        case .transferOpened(let payload): payload
        case .offerFile(let payload): payload
        case .fileHeld(let payload): payload
        case .fileBlock(let payload): payload
        case .blockSaved(let payload): payload
        case .finishFile(let payload): payload
        case .makeFolder(let payload): payload
        case .fileResult(let payload): payload
        case .finishTransfer(let payload): payload
        case .transferFinished(let payload): payload
        case .dropTransfer(let payload): payload
        case .openShared(let payload): payload
        case .fetchFile(let payload): payload
        case .fetchStarted(let payload): payload
        case .fetchData(let payload): payload
        case .fetchEnded(let payload): payload
        }
    }
}

public struct Hello: LinkPayload {
    public static let type = LinkMessageType.hello
    public var major: UInt8
    public var minor: UInt8
    public var channel: Channel
    public var session: UUID
    public var build: String

    public init(major: UInt8, minor: UInt8, channel: Channel, session: UUID, build: String) {
        self.major = major
        self.minor = minor
        self.channel = channel
        self.session = session
        self.build = build
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        major = try reader.u8("major")
        minor = try reader.u8("minor")
        channel = try reader.enumeration("channel")
        session = try reader.id("session")
        build = try reader.string("build")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u8(major, "major")
        try writer.u8(minor, "minor")
        try writer.enumeration(channel, "channel")
        try writer.id(session, "session")
        try writer.string(build, "build")
    }
}

public struct Welcome: LinkPayload {
    public static let type = LinkMessageType.welcome
    public var major: UInt8
    public var minor: UInt8
    public var build: String
    public var model: String
    public var heldSessions: UInt8

    public init(major: UInt8, minor: UInt8, build: String, model: String, heldSessions: UInt8) {
        self.major = major
        self.minor = minor
        self.build = build
        self.model = model
        self.heldSessions = heldSessions
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        major = try reader.u8("major")
        minor = try reader.u8("minor")
        build = try reader.string("build")
        model = try reader.string("model")
        heldSessions = try reader.u8("heldSessions")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u8(major, "major")
        try writer.u8(minor, "minor")
        try writer.string(build, "build")
        try writer.string(model, "model")
        try writer.u8(heldSessions, "heldSessions")
    }
}

public struct Failure: LinkPayload {
    public static let type = LinkMessageType.failure
    public var code: ErrorCode
    public var detail: String

    public init(code: ErrorCode, detail: String) {
        self.code = code
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        code = try reader.enumeration("code")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(code, "code")
        try writer.string(detail, "detail")
    }
}

public struct Ping: LinkPayload {
    public static let type = LinkMessageType.ping
    public var sequence: UInt32
    public var macTimeUs: UInt64

    public init(sequence: UInt32, macTimeUs: UInt64) {
        self.sequence = sequence
        self.macTimeUs = macTimeUs
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        sequence = try reader.u32("sequence")
        macTimeUs = try reader.u64("macTimeUs")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(sequence, "sequence")
        try writer.u64(macTimeUs, "macTimeUs")
    }
}

public struct Pong: LinkPayload {
    public static let type = LinkMessageType.pong
    public var sequence: UInt32
    public var macTimeUs: UInt64
    public var phoneTimeUs: UInt64

    public init(sequence: UInt32, macTimeUs: UInt64, phoneTimeUs: UInt64) {
        self.sequence = sequence
        self.macTimeUs = macTimeUs
        self.phoneTimeUs = phoneTimeUs
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        sequence = try reader.u32("sequence")
        macTimeUs = try reader.u64("macTimeUs")
        phoneTimeUs = try reader.u64("phoneTimeUs")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(sequence, "sequence")
        try writer.u64(macTimeUs, "macTimeUs")
        try writer.u64(phoneTimeUs, "phoneTimeUs")
    }
}

public struct OpenSession: LinkPayload {
    public static let type = LinkMessageType.openSession
    public var session: UUID
    public var width: UInt16
    public var height: UInt16
    public var dpi: UInt16
    public var maxFps: UInt8
    public var systemBars: Bool
    public var videoCodec: VideoCodec
    public var bitRate: UInt32
    public var audioCodec: AudioCodec
    public var startApp: String

    public init(session: UUID, width: UInt16, height: UInt16, dpi: UInt16, maxFps: UInt8, systemBars: Bool, videoCodec: VideoCodec, bitRate: UInt32, audioCodec: AudioCodec, startApp: String) {
        self.session = session
        self.width = width
        self.height = height
        self.dpi = dpi
        self.maxFps = maxFps
        self.systemBars = systemBars
        self.videoCodec = videoCodec
        self.bitRate = bitRate
        self.audioCodec = audioCodec
        self.startApp = startApp
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        session = try reader.id("session")
        width = try reader.u16("width")
        height = try reader.u16("height")
        dpi = try reader.u16("dpi")
        maxFps = try reader.u8("maxFps")
        systemBars = try reader.bool("systemBars")
        videoCodec = try reader.enumeration("videoCodec")
        bitRate = try reader.u32("bitRate")
        audioCodec = try reader.enumeration("audioCodec")
        startApp = try reader.string("startApp")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.id(session, "session")
        try writer.u16(width, "width")
        try writer.u16(height, "height")
        try writer.u16(dpi, "dpi")
        try writer.u8(maxFps, "maxFps")
        try writer.bool(systemBars, "systemBars")
        try writer.enumeration(videoCodec, "videoCodec")
        try writer.u32(bitRate, "bitRate")
        try writer.enumeration(audioCodec, "audioCodec")
        try writer.string(startApp, "startApp")
    }
}

public struct SessionOpened: LinkPayload {
    public static let type = LinkMessageType.sessionOpened
    public var session: UUID
    public var resumed: Bool
    public var displayId: UInt32
    public var width: UInt16
    public var height: UInt16

    public init(session: UUID, resumed: Bool, displayId: UInt32, width: UInt16, height: UInt16) {
        self.session = session
        self.resumed = resumed
        self.displayId = displayId
        self.width = width
        self.height = height
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        session = try reader.id("session")
        resumed = try reader.bool("resumed")
        displayId = try reader.u32("displayId")
        width = try reader.u16("width")
        height = try reader.u16("height")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.id(session, "session")
        try writer.bool(resumed, "resumed")
        try writer.u32(displayId, "displayId")
        try writer.u16(width, "width")
        try writer.u16(height, "height")
    }
}

public struct CloseSession: LinkPayload {
    public static let type = LinkMessageType.closeSession
    public var session: UUID

    public init(session: UUID) {
        self.session = session
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        session = try reader.id("session")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.id(session, "session")
    }
}

public struct SessionEnded: LinkPayload {
    public static let type = LinkMessageType.sessionEnded
    public var session: UUID
    public var reason: EndReason

    public init(session: UUID, reason: EndReason) {
        self.session = session
        self.reason = reason
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        session = try reader.id("session")
        reason = try reader.enumeration("reason")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.id(session, "session")
        try writer.enumeration(reason, "reason")
    }
}

public struct SetBitRate: LinkPayload {
    public static let type = LinkMessageType.setBitRate
    public var bitsPerSecond: UInt32

    public init(bitsPerSecond: UInt32) {
        self.bitsPerSecond = bitsPerSecond
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        bitsPerSecond = try reader.u32("bitsPerSecond")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(bitsPerSecond, "bitsPerSecond")
    }
}

public struct RequestKeyFrame: LinkPayload {
    public static let type = LinkMessageType.requestKeyFrame

    public init() {}

    public init(from reader: inout PayloadReader) {}

    public func write(to writer: inout PayloadWriter) {}
}

public struct SetVideoPaused: LinkPayload {
    public static let type = LinkMessageType.setVideoPaused
    public var paused: Bool

    public init(paused: Bool) {
        self.paused = paused
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        paused = try reader.bool("paused")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bool(paused, "paused")
    }
}

public struct ScrcpyControl: LinkPayload {
    public static let type = LinkMessageType.scrcpyControl
    public var message: Data

    public init(message: Data) {
        self.message = message
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        message = try reader.bytes("message")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bytes(message, "message")
    }
}

public struct ScrcpyDevice: LinkPayload {
    public static let type = LinkMessageType.scrcpyDevice
    public var message: Data

    public init(message: Data) {
        self.message = message
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        message = try reader.bytes("message")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bytes(message, "message")
    }
}

public struct LinkReport: LinkPayload {
    public static let type = LinkMessageType.linkReport
    public var queuedBytes: UInt32
    public var oldestQueuedMs: UInt16
    public var droppedFrames: UInt32
    public var bitRate: UInt32

    public init(queuedBytes: UInt32, oldestQueuedMs: UInt16, droppedFrames: UInt32, bitRate: UInt32) {
        self.queuedBytes = queuedBytes
        self.oldestQueuedMs = oldestQueuedMs
        self.droppedFrames = droppedFrames
        self.bitRate = bitRate
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        queuedBytes = try reader.u32("queuedBytes")
        oldestQueuedMs = try reader.u16("oldestQueuedMs")
        droppedFrames = try reader.u32("droppedFrames")
        bitRate = try reader.u32("bitRate")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(queuedBytes, "queuedBytes")
        try writer.u16(oldestQueuedMs, "oldestQueuedMs")
        try writer.u32(droppedFrames, "droppedFrames")
        try writer.u32(bitRate, "bitRate")
    }
}

public struct OpenHome: LinkPayload {
    public static let type = LinkMessageType.openHome

    public init() {}

    public init(from reader: inout PayloadReader) {}

    public func write(to writer: inout PayloadWriter) {}
}

public struct HomeResult: LinkPayload {
    public static let type = LinkMessageType.homeResult
    public var outcome: HomeOutcome
    public var detail: String

    public init(outcome: HomeOutcome, detail: String) {
        self.outcome = outcome
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        outcome = try reader.enumeration("outcome")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(outcome, "outcome")
        try writer.string(detail, "detail")
    }
}

public struct ResizeDisplay: LinkPayload {
    public static let type = LinkMessageType.resizeDisplay
    public var width: UInt16
    public var height: UInt16
    public var dpi: UInt16

    public init(width: UInt16, height: UInt16, dpi: UInt16) {
        self.width = width
        self.height = height
        self.dpi = dpi
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        width = try reader.u16("width")
        height = try reader.u16("height")
        dpi = try reader.u16("dpi")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u16(width, "width")
        try writer.u16(height, "height")
        try writer.u16(dpi, "dpi")
    }
}

public struct PhoneScreen: LinkPayload {
    public static let type = LinkMessageType.phoneScreen
    public var width: UInt16
    public var height: UInt16
    public var dpi: UInt16

    public init(width: UInt16, height: UInt16, dpi: UInt16) {
        self.width = width
        self.height = height
        self.dpi = dpi
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        width = try reader.u16("width")
        height = try reader.u16("height")
        dpi = try reader.u16("dpi")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u16(width, "width")
        try writer.u16(height, "height")
        try writer.u16(dpi, "dpi")
    }
}

public struct VideoConfig: LinkPayload {
    public static let type = LinkMessageType.videoConfig
    public var codec: VideoCodec
    public var width: UInt16
    public var height: UInt16
    public var parameterSets: Data

    public init(codec: VideoCodec, width: UInt16, height: UInt16, parameterSets: Data) {
        self.codec = codec
        self.width = width
        self.height = height
        self.parameterSets = parameterSets
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        codec = try reader.enumeration("codec")
        width = try reader.u16("width")
        height = try reader.u16("height")
        parameterSets = try reader.bytes("parameterSets")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(codec, "codec")
        try writer.u16(width, "width")
        try writer.u16(height, "height")
        try writer.bytes(parameterSets, "parameterSets")
    }
}

public struct VideoFrame: LinkPayload {
    public static let type = LinkMessageType.videoFrame
    public var timeUs: UInt64
    public var keyFrame: Bool
    public var data: Data

    public init(timeUs: UInt64, keyFrame: Bool, data: Data) {
        self.timeUs = timeUs
        self.keyFrame = keyFrame
        self.data = data
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        timeUs = try reader.u64("timeUs")
        keyFrame = try reader.bool("keyFrame")
        data = try reader.bytes("data")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u64(timeUs, "timeUs")
        try writer.bool(keyFrame, "keyFrame")
        try writer.bytes(data, "data")
    }
}

public struct AudioConfig: LinkPayload {
    public static let type = LinkMessageType.audioConfig
    public var codec: AudioCodec
    public var sampleRate: UInt32
    public var channels: UInt8
    public var setup: Data

    public init(codec: AudioCodec, sampleRate: UInt32, channels: UInt8, setup: Data) {
        self.codec = codec
        self.sampleRate = sampleRate
        self.channels = channels
        self.setup = setup
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        codec = try reader.enumeration("codec")
        sampleRate = try reader.u32("sampleRate")
        channels = try reader.u8("channels")
        setup = try reader.bytes("setup")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(codec, "codec")
        try writer.u32(sampleRate, "sampleRate")
        try writer.u8(channels, "channels")
        try writer.bytes(setup, "setup")
    }
}

public struct AudioPacket: LinkPayload {
    public static let type = LinkMessageType.audioPacket
    public var timeUs: UInt64
    public var data: Data

    public init(timeUs: UInt64, data: Data) {
        self.timeUs = timeUs
        self.data = data
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        timeUs = try reader.u64("timeUs")
        data = try reader.bytes("data")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u64(timeUs, "timeUs")
        try writer.bytes(data, "data")
    }
}

public struct ListTasks: LinkPayload {
    public static let type = LinkMessageType.listTasks
    public var request: UInt32

    public init(request: UInt32) {
        self.request = request
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
    }
}

public struct TaskInfo: LinkPayload {
    public static let type = LinkMessageType.taskInfo
    public var request: UInt32
    public var task: UInt32
    public var app: String
    public var label: String
    public var visible: Bool
    public var hasPicture: Bool

    public init(request: UInt32, task: UInt32, app: String, label: String, visible: Bool, hasPicture: Bool) {
        self.request = request
        self.task = task
        self.app = app
        self.label = label
        self.visible = visible
        self.hasPicture = hasPicture
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        task = try reader.u32("task")
        app = try reader.string("app")
        label = try reader.string("label")
        visible = try reader.bool("visible")
        hasPicture = try reader.bool("hasPicture")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.u32(task, "task")
        try writer.string(app, "app")
        try writer.string(label, "label")
        try writer.bool(visible, "visible")
        try writer.bool(hasPicture, "hasPicture")
    }
}

public struct TaskList: LinkPayload {
    public static let type = LinkMessageType.taskList
    public var request: UInt32
    public var outcome: TaskOutcome
    public var count: UInt8
    public var detail: String

    public init(request: UInt32, outcome: TaskOutcome, count: UInt8, detail: String) {
        self.request = request
        self.outcome = outcome
        self.count = count
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        outcome = try reader.enumeration("outcome")
        count = try reader.u8("count")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.enumeration(outcome, "outcome")
        try writer.u8(count, "count")
        try writer.string(detail, "detail")
    }
}

public struct GetTaskPicture: LinkPayload {
    public static let type = LinkMessageType.getTaskPicture
    public var request: UInt32
    public var task: UInt32

    public init(request: UInt32, task: UInt32) {
        self.request = request
        self.task = task
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        task = try reader.u32("task")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.u32(task, "task")
    }
}

public struct TaskPicture: LinkPayload {
    public static let type = LinkMessageType.taskPicture
    public var request: UInt32
    public var task: UInt32
    public var width: UInt16
    public var height: UInt16
    public var jpeg: Data
    public var icon: Data

    public init(request: UInt32, task: UInt32, width: UInt16, height: UInt16, jpeg: Data, icon: Data) {
        self.request = request
        self.task = task
        self.width = width
        self.height = height
        self.jpeg = jpeg
        self.icon = icon
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        task = try reader.u32("task")
        width = try reader.u16("width")
        height = try reader.u16("height")
        jpeg = try reader.bytes("jpeg")
        icon = try reader.bytes("icon")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.u32(task, "task")
        try writer.u16(width, "width")
        try writer.u16(height, "height")
        try writer.bytes(jpeg, "jpeg")
        try writer.bytes(icon, "icon")
    }
}

public struct TaskCommand: LinkPayload {
    public static let type = LinkMessageType.taskCommand
    public var request: UInt32
    public var task: UInt32
    public var action: TaskAction

    public init(request: UInt32, task: UInt32, action: TaskAction) {
        self.request = request
        self.task = task
        self.action = action
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        task = try reader.u32("task")
        action = try reader.enumeration("action")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.u32(task, "task")
        try writer.enumeration(action, "action")
    }
}

public struct TaskResult: LinkPayload {
    public static let type = LinkMessageType.taskResult
    public var request: UInt32
    public var task: UInt32
    public var outcome: TaskOutcome
    public var detail: String

    public init(request: UInt32, task: UInt32, outcome: TaskOutcome, detail: String) {
        self.request = request
        self.task = task
        self.outcome = outcome
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        task = try reader.u32("task")
        outcome = try reader.enumeration("outcome")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.u32(task, "task")
        try writer.enumeration(outcome, "outcome")
        try writer.string(detail, "detail")
    }
}

public struct FrontApp: LinkPayload {
    public static let type = LinkMessageType.frontApp
    public var task: UInt32
    public var app: String
    public var label: String
    public var hidesTopBar: Bool
    public var hidesBottomBar: Bool

    public init(task: UInt32, app: String, label: String, hidesTopBar: Bool, hidesBottomBar: Bool) {
        self.task = task
        self.app = app
        self.label = label
        self.hidesTopBar = hidesTopBar
        self.hidesBottomBar = hidesBottomBar
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        task = try reader.u32("task")
        app = try reader.string("app")
        label = try reader.string("label")
        hidesTopBar = try reader.bool("hidesTopBar")
        hidesBottomBar = try reader.bool("hidesBottomBar")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(task, "task")
        try writer.string(app, "app")
        try writer.string(label, "label")
        try writer.bool(hidesTopBar, "hidesTopBar")
        try writer.bool(hidesBottomBar, "hidesBottomBar")
    }
}

public struct ReserveBars: LinkPayload {
    public static let type = LinkMessageType.reserveBars
    public var top: UInt16
    public var bottom: UInt16

    public init(top: UInt16, bottom: UInt16) {
        self.top = top
        self.bottom = bottom
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        top = try reader.u16("top")
        bottom = try reader.u16("bottom")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u16(top, "top")
        try writer.u16(bottom, "bottom")
    }
}

public struct BarsReserved: LinkPayload {
    public static let type = LinkMessageType.barsReserved
    public var outcome: TaskOutcome
    public var detail: String

    public init(outcome: TaskOutcome, detail: String) {
        self.outcome = outcome
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        outcome = try reader.enumeration("outcome")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(outcome, "outcome")
        try writer.string(detail, "detail")
    }
}

public struct CheckHidden: LinkPayload {
    public static let type = LinkMessageType.checkHidden

    public init() {}

    public init(from reader: inout PayloadReader) {}

    public func write(to writer: inout PayloadWriter) {}
}

public struct HiddenResult: LinkPayload {
    public static let type = LinkMessageType.hiddenResult
    public var task: UInt32
    public var hidden: Bool

    public init(task: UInt32, hidden: Bool) {
        self.task = task
        self.hidden = hidden
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        task = try reader.u32("task")
        hidden = try reader.bool("hidden")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(task, "task")
        try writer.bool(hidden, "hidden")
    }
}

public struct GoBack: LinkPayload {
    public static let type = LinkMessageType.goBack

    public init() {}

    public init(from reader: inout PayloadReader) {}

    public func write(to writer: inout PayloadWriter) {}
}

public struct BackResult: LinkPayload {
    public static let type = LinkMessageType.backResult
    public var outcome: TaskOutcome
    public var detail: String

    public init(outcome: TaskOutcome, detail: String) {
        self.outcome = outcome
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        outcome = try reader.enumeration("outcome")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(outcome, "outcome")
        try writer.string(detail, "detail")
    }
}

public struct OpenOnPhone: LinkPayload {
    public static let type = LinkMessageType.openOnPhone
    public var task: UInt32

    public init(task: UInt32) {
        self.task = task
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        task = try reader.u32("task")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(task, "task")
    }
}

public struct OpenedOnPhone: LinkPayload {
    public static let type = LinkMessageType.openedOnPhone
    public var outcome: TaskOutcome
    public var detail: String

    public init(outcome: TaskOutcome, detail: String) {
        self.outcome = outcome
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        outcome = try reader.enumeration("outcome")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(outcome, "outcome")
        try writer.string(detail, "detail")
    }
}

public struct PhoneStatus: LinkPayload {
    public static let type = LinkMessageType.phoneStatus
    public var battery: UInt8
    public var charging: Bool
    public var wifi: UInt8
    public var mobile: UInt8
    public var clock24: Bool
    public var timeZone: String

    public init(battery: UInt8, charging: Bool, wifi: UInt8, mobile: UInt8, clock24: Bool, timeZone: String) {
        self.battery = battery
        self.charging = charging
        self.wifi = wifi
        self.mobile = mobile
        self.clock24 = clock24
        self.timeZone = timeZone
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        battery = try reader.u8("battery")
        charging = try reader.bool("charging")
        wifi = try reader.u8("wifi")
        mobile = try reader.u8("mobile")
        clock24 = try reader.bool("clock24")
        timeZone = try reader.string("timeZone")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u8(battery, "battery")
        try writer.bool(charging, "charging")
        try writer.u8(wifi, "wifi")
        try writer.u8(mobile, "mobile")
        try writer.bool(clock24, "clock24")
        try writer.string(timeZone, "timeZone")
    }
}

public struct PhoneStyle: LinkPayload {
    public static let type = LinkMessageType.phoneStyle
    public var textScale: UInt16
    public var batteryPercent: Bool
    public var backArrow: UInt32
    public var backDisc: UInt32

    public init(textScale: UInt16, batteryPercent: Bool, backArrow: UInt32, backDisc: UInt32) {
        self.textScale = textScale
        self.batteryPercent = batteryPercent
        self.backArrow = backArrow
        self.backDisc = backDisc
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        textScale = try reader.u16("textScale")
        batteryPercent = try reader.bool("batteryPercent")
        backArrow = try reader.u32("backArrow")
        backDisc = try reader.u32("backDisc")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u16(textScale, "textScale")
        try writer.bool(batteryPercent, "batteryPercent")
        try writer.u32(backArrow, "backArrow")
        try writer.u32(backDisc, "backDisc")
    }
}

public struct AppOnPhone: LinkPayload {
    public static let type = LinkMessageType.appOnPhone
    public var task: UInt32
    public var app: String
    public var label: String
    public var icon: Data

    public init(task: UInt32, app: String, label: String, icon: Data) {
        self.task = task
        self.app = app
        self.label = label
        self.icon = icon
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        task = try reader.u32("task")
        app = try reader.string("app")
        label = try reader.string("label")
        icon = try reader.bytes("icon")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(task, "task")
        try writer.string(app, "app")
        try writer.string(label, "label")
        try writer.bytes(icon, "icon")
    }
}

public struct ListApps: LinkPayload {
    public static let type = LinkMessageType.listApps
    public var request: UInt32

    public init(request: UInt32) {
        self.request = request
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
    }
}

public struct AppEntry: LinkPayload {
    public static let type = LinkMessageType.appEntry
    public var request: UInt32
    public var component: String
    public var profile: UInt32
    public var label: String
    public var iconHash: UInt32
    public var paused: Bool
    public var work: Bool

    public init(request: UInt32, component: String, profile: UInt32, label: String, iconHash: UInt32, paused: Bool, work: Bool) {
        self.request = request
        self.component = component
        self.profile = profile
        self.label = label
        self.iconHash = iconHash
        self.paused = paused
        self.work = work
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        component = try reader.string("component")
        profile = try reader.u32("profile")
        label = try reader.string("label")
        iconHash = try reader.u32("iconHash")
        paused = try reader.bool("paused")
        work = try reader.bool("work")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.string(component, "component")
        try writer.u32(profile, "profile")
        try writer.string(label, "label")
        try writer.u32(iconHash, "iconHash")
        try writer.bool(paused, "paused")
        try writer.bool(work, "work")
    }
}

public struct AppList: LinkPayload {
    public static let type = LinkMessageType.appList
    public var request: UInt32
    public var outcome: TaskOutcome
    public var count: UInt16
    public var detail: String
    public var iconCorner: UInt16

    public init(request: UInt32, outcome: TaskOutcome, count: UInt16, detail: String, iconCorner: UInt16) {
        self.request = request
        self.outcome = outcome
        self.count = count
        self.detail = detail
        self.iconCorner = iconCorner
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        outcome = try reader.enumeration("outcome")
        count = try reader.u16("count")
        detail = try reader.string("detail")
        iconCorner = try reader.u16("iconCorner")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.enumeration(outcome, "outcome")
        try writer.u16(count, "count")
        try writer.string(detail, "detail")
        try writer.u16(iconCorner, "iconCorner")
    }
}

public struct AppsChanged: LinkPayload {
    public static let type = LinkMessageType.appsChanged

    public init() {}

    public init(from reader: inout PayloadReader) {}

    public func write(to writer: inout PayloadWriter) {}
}

public struct GetAppIcon: LinkPayload {
    public static let type = LinkMessageType.getAppIcon
    public var request: UInt32
    public var component: String
    public var profile: UInt32

    public init(request: UInt32, component: String, profile: UInt32) {
        self.request = request
        self.component = component
        self.profile = profile
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        component = try reader.string("component")
        profile = try reader.u32("profile")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.string(component, "component")
        try writer.u32(profile, "profile")
    }
}

public struct AppIcon: LinkPayload {
    public static let type = LinkMessageType.appIcon
    public var request: UInt32
    public var component: String
    public var profile: UInt32
    public var png: Data
    public var startColor: UInt32

    public init(request: UInt32, component: String, profile: UInt32, png: Data, startColor: UInt32) {
        self.request = request
        self.component = component
        self.profile = profile
        self.png = png
        self.startColor = startColor
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        component = try reader.string("component")
        profile = try reader.u32("profile")
        png = try reader.bytes("png")
        startColor = try reader.u32("startColor")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.string(component, "component")
        try writer.u32(profile, "profile")
        try writer.bytes(png, "png")
        try writer.u32(startColor, "startColor")
    }
}

public struct LaunchApp: LinkPayload {
    public static let type = LinkMessageType.launchApp
    public var request: UInt32
    public var component: String
    public var profile: UInt32

    public init(request: UInt32, component: String, profile: UInt32) {
        self.request = request
        self.component = component
        self.profile = profile
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        component = try reader.string("component")
        profile = try reader.u32("profile")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.string(component, "component")
        try writer.u32(profile, "profile")
    }
}

public struct LaunchResult: LinkPayload {
    public static let type = LinkMessageType.launchResult
    public var request: UInt32
    public var outcome: TaskOutcome
    public var detail: String

    public init(request: UInt32, outcome: TaskOutcome, detail: String) {
        self.request = request
        self.outcome = outcome
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        outcome = try reader.enumeration("outcome")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.enumeration(outcome, "outcome")
        try writer.string(detail, "detail")
    }
}

public struct GetWallpaper: LinkPayload {
    public static let type = LinkMessageType.getWallpaper
    public var known: UInt32

    public init(known: UInt32) {
        self.known = known
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        known = try reader.u32("known")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(known, "known")
    }
}

public struct PhoneWallpaper: LinkPayload {
    public static let type = LinkMessageType.phoneWallpaper
    public var number: UInt32
    public var changed: Bool
    public var jpeg: Data

    public init(number: UInt32, changed: Bool, jpeg: Data) {
        self.number = number
        self.changed = changed
        self.jpeg = jpeg
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        number = try reader.u32("number")
        changed = try reader.bool("changed")
        jpeg = try reader.bytes("jpeg")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(number, "number")
        try writer.bool(changed, "changed")
        try writer.bytes(jpeg, "jpeg")
    }
}

public struct CheckUninstall: LinkPayload {
    public static let type = LinkMessageType.checkUninstall
    public var request: UInt32
    public var component: String
    public var profile: UInt32

    public init(request: UInt32, component: String, profile: UInt32) {
        self.request = request
        self.component = component
        self.profile = profile
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        component = try reader.string("component")
        profile = try reader.u32("profile")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.string(component, "component")
        try writer.u32(profile, "profile")
    }
}

public struct UninstallApp: LinkPayload {
    public static let type = LinkMessageType.uninstallApp
    public var request: UInt32
    public var component: String
    public var profile: UInt32

    public init(request: UInt32, component: String, profile: UInt32) {
        self.request = request
        self.component = component
        self.profile = profile
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        component = try reader.string("component")
        profile = try reader.u32("profile")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.string(component, "component")
        try writer.u32(profile, "profile")
    }
}

public struct UninstallResult: LinkPayload {
    public static let type = LinkMessageType.uninstallResult
    public var request: UInt32
    public var outcome: TaskOutcome
    public var detail: String

    public init(request: UInt32, outcome: TaskOutcome, detail: String) {
        self.request = request
        self.outcome = outcome
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        outcome = try reader.enumeration("outcome")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.enumeration(outcome, "outcome")
        try writer.string(detail, "detail")
    }
}

public struct ConfirmOnPhone: LinkPayload {
    public static let type = LinkMessageType.confirmOnPhone
    public var asks: Bool

    public init(asks: Bool) {
        self.asks = asks
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        asks = try reader.bool("asks")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bool(asks, "asks")
    }
}

public struct TouchpadScroll: LinkPayload {
    public static let type = LinkMessageType.touchpadScroll
    public var action: TouchpadAction
    public var x: UInt16
    public var y: UInt16
    public var width: UInt16
    public var height: UInt16
    public var dx: UInt32
    public var dy: UInt32
    public var timeMs: UInt64

    public init(action: TouchpadAction, x: UInt16, y: UInt16, width: UInt16, height: UInt16, dx: UInt32, dy: UInt32, timeMs: UInt64) {
        self.action = action
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.dx = dx
        self.dy = dy
        self.timeMs = timeMs
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        action = try reader.enumeration("action")
        x = try reader.u16("x")
        y = try reader.u16("y")
        width = try reader.u16("width")
        height = try reader.u16("height")
        dx = try reader.u32("dx")
        dy = try reader.u32("dy")
        timeMs = try reader.u64("timeMs")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(action, "action")
        try writer.u16(x, "x")
        try writer.u16(y, "y")
        try writer.u16(width, "width")
        try writer.u16(height, "height")
        try writer.u32(dx, "dx")
        try writer.u32(dy, "dy")
        try writer.u64(timeMs, "timeMs")
    }
}

public struct TouchPair: LinkPayload {
    public static let type = LinkMessageType.touchPair
    public var action: TouchpadAction
    public var x0: UInt16
    public var y0: UInt16
    public var x1: UInt16
    public var y1: UInt16
    public var width: UInt16
    public var height: UInt16
    public var timeMs: UInt64

    public init(action: TouchpadAction, x0: UInt16, y0: UInt16, x1: UInt16, y1: UInt16, width: UInt16, height: UInt16, timeMs: UInt64) {
        self.action = action
        self.x0 = x0
        self.y0 = y0
        self.x1 = x1
        self.y1 = y1
        self.width = width
        self.height = height
        self.timeMs = timeMs
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        action = try reader.enumeration("action")
        x0 = try reader.u16("x0")
        y0 = try reader.u16("y0")
        x1 = try reader.u16("x1")
        y1 = try reader.u16("y1")
        width = try reader.u16("width")
        height = try reader.u16("height")
        timeMs = try reader.u64("timeMs")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(action, "action")
        try writer.u16(x0, "x0")
        try writer.u16(y0, "y0")
        try writer.u16(x1, "x1")
        try writer.u16(y1, "y1")
        try writer.u16(width, "width")
        try writer.u16(height, "height")
        try writer.u64(timeMs, "timeMs")
    }
}

public struct EditText: LinkPayload {
    public static let type = LinkMessageType.editText
    public var sequence: UInt32
    public var action: TextAction
    public var before: UInt16
    public var length: UInt16
    public var text: String
    public var caret: UInt16

    public init(sequence: UInt32, action: TextAction, before: UInt16, length: UInt16, text: String, caret: UInt16) {
        self.sequence = sequence
        self.action = action
        self.before = before
        self.length = length
        self.text = text
        self.caret = caret
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        sequence = try reader.u32("sequence")
        action = try reader.enumeration("action")
        before = try reader.u16("before")
        length = try reader.u16("length")
        text = try reader.string("text")
        caret = try reader.u16("caret")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(sequence, "sequence")
        try writer.enumeration(action, "action")
        try writer.u16(before, "before")
        try writer.u16(length, "length")
        try writer.string(text, "text")
        try writer.u16(caret, "caret")
    }
}

public struct PressKey: LinkPayload {
    public static let type = LinkMessageType.pressKey
    public var sequence: UInt32
    public var key: UInt16
    public var modifiers: UInt32

    public init(sequence: UInt32, key: UInt16, modifiers: UInt32) {
        self.sequence = sequence
        self.key = key
        self.modifiers = modifiers
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        sequence = try reader.u32("sequence")
        key = try reader.u16("key")
        modifiers = try reader.u32("modifiers")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(sequence, "sequence")
        try writer.u16(key, "key")
        try writer.u32(modifiers, "modifiers")
    }
}

public struct TextField: LinkPayload {
    public static let type = LinkMessageType.textField
    public var field: UInt32
    public var kind: TextKind
    public var sequence: UInt32
    public var text: String
    public var selectionStart: UInt16
    public var selectionEnd: UInt16
    public var marked: Bool

    public init(field: UInt32, kind: TextKind, sequence: UInt32, text: String, selectionStart: UInt16, selectionEnd: UInt16, marked: Bool) {
        self.field = field
        self.kind = kind
        self.sequence = sequence
        self.text = text
        self.selectionStart = selectionStart
        self.selectionEnd = selectionEnd
        self.marked = marked
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        field = try reader.u32("field")
        kind = try reader.enumeration("kind")
        sequence = try reader.u32("sequence")
        text = try reader.string("text")
        selectionStart = try reader.u16("selectionStart")
        selectionEnd = try reader.u16("selectionEnd")
        marked = try reader.bool("marked")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(field, "field")
        try writer.enumeration(kind, "kind")
        try writer.u32(sequence, "sequence")
        try writer.string(text, "text")
        try writer.u16(selectionStart, "selectionStart")
        try writer.u16(selectionEnd, "selectionEnd")
        try writer.bool(marked, "marked")
    }
}

public struct TextCaret: LinkPayload {
    public static let type = LinkMessageType.textCaret
    public var field: UInt32
    public var x: UInt16
    public var top: UInt16
    public var bottom: UInt16

    public init(field: UInt32, x: UInt16, top: UInt16, bottom: UInt16) {
        self.field = field
        self.x = x
        self.top = top
        self.bottom = bottom
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        field = try reader.u32("field")
        x = try reader.u16("x")
        top = try reader.u16("top")
        bottom = try reader.u16("bottom")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(field, "field")
        try writer.u16(x, "x")
        try writer.u16(top, "top")
        try writer.u16(bottom, "bottom")
    }
}

public struct HardKeyboard: LinkPayload {
    public static let type = LinkMessageType.hardKeyboard
    public var ready: Bool

    public init(ready: Bool) {
        self.ready = ready
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        ready = try reader.bool("ready")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bool(ready, "ready")
    }
}

public struct HardKeys: LinkPayload {
    public static let type = LinkMessageType.hardKeys
    public var modifiers: UInt8
    public var capsLock: Bool
    public var keys: Data

    public init(modifiers: UInt8, capsLock: Bool, keys: Data) {
        self.modifiers = modifiers
        self.capsLock = capsLock
        self.keys = keys
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        modifiers = try reader.u8("modifiers")
        capsLock = try reader.bool("capsLock")
        keys = try reader.bytes("keys")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u8(modifiers, "modifiers")
        try writer.bool(capsLock, "capsLock")
        try writer.bytes(keys, "keys")
    }
}

public struct BackGesture: LinkPayload {
    public static let type = LinkMessageType.backGesture
    public var action: TouchpadAction
    public var fromLeft: Bool
    public var x: UInt16
    public var y: UInt16
    public var progress: UInt16
    public var goesBack: Bool

    public init(action: TouchpadAction, fromLeft: Bool, x: UInt16, y: UInt16, progress: UInt16, goesBack: Bool) {
        self.action = action
        self.fromLeft = fromLeft
        self.x = x
        self.y = y
        self.progress = progress
        self.goesBack = goesBack
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        action = try reader.enumeration("action")
        fromLeft = try reader.bool("fromLeft")
        x = try reader.u16("x")
        y = try reader.u16("y")
        progress = try reader.u16("progress")
        goesBack = try reader.bool("goesBack")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(action, "action")
        try writer.bool(fromLeft, "fromLeft")
        try writer.u16(x, "x")
        try writer.u16(y, "y")
        try writer.u16(progress, "progress")
        try writer.bool(goesBack, "goesBack")
    }
}

public struct AppDepth: LinkPayload {
    public static let type = LinkMessageType.appDepth
    public var task: UInt32
    public var screens: UInt16

    public init(task: UInt32, screens: UInt16) {
        self.task = task
        self.screens = screens
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        task = try reader.u32("task")
        screens = try reader.u16("screens")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(task, "task")
        try writer.u16(screens, "screens")
    }
}

public struct BackTarget: LinkPayload {
    public static let type = LinkMessageType.backTarget
    public var task: UInt32
    public var previousScreen: Bool

    public init(task: UInt32, previousScreen: Bool) {
        self.task = task
        self.previousScreen = previousScreen
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        task = try reader.u32("task")
        previousScreen = try reader.bool("previousScreen")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(task, "task")
        try writer.bool(previousScreen, "previousScreen")
    }
}

public struct ShareFile: LinkPayload {
    public static let type = LinkMessageType.shareFile
    public var file: UUID
    public var name: String
    public var mime: String
    public var size: UInt64

    public init(file: UUID, name: String, mime: String, size: UInt64) {
        self.file = file
        self.name = name
        self.mime = mime
        self.size = size
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        file = try reader.id("file")
        name = try reader.string("name")
        mime = try reader.string("mime")
        size = try reader.u64("size")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.id(file, "file")
        try writer.string(name, "name")
        try writer.string(mime, "mime")
        try writer.u64(size, "size")
    }
}

public struct PrepareDrag: LinkPayload {
    public static let type = LinkMessageType.prepareDrag
    public var drag: UInt32
    public var display: UInt32
    public var files: UInt8

    public init(drag: UInt32, display: UInt32, files: UInt8) {
        self.drag = drag
        self.display = display
        self.files = files
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        drag = try reader.u32("drag")
        display = try reader.u32("display")
        files = try reader.u8("files")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(drag, "drag")
        try writer.u32(display, "display")
        try writer.u8(files, "files")
    }
}

public struct DragState: LinkPayload {
    public static let type = LinkMessageType.dragState
    public var drag: UInt32
    public var step: DragStep

    public init(drag: UInt32, step: DragStep) {
        self.drag = drag
        self.step = step
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        drag = try reader.u32("drag")
        step = try reader.enumeration("step")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(drag, "drag")
        try writer.enumeration(step, "step")
    }
}

public struct WantFile: LinkPayload {
    public static let type = LinkMessageType.wantFile
    public var file: UUID

    public init(file: UUID) {
        self.file = file
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        file = try reader.id("file")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.id(file, "file")
    }
}

public struct FileUnavailable: LinkPayload {
    public static let type = LinkMessageType.fileUnavailable
    public var file: UUID

    public init(file: UUID) {
        self.file = file
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        file = try reader.id("file")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.id(file, "file")
    }
}

public struct PhoneDrag: LinkPayload {
    public static let type = LinkMessageType.phoneDrag
    public var display: UInt32
    public var active: Bool

    public init(display: UInt32, active: Bool) {
        self.display = display
        self.active = active
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        display = try reader.u32("display")
        active = try reader.bool("active")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(display, "display")
        try writer.bool(active, "active")
    }
}

public struct PhoneItem: LinkPayload {
    public static let type = LinkMessageType.phoneItem
    public var file: UUID
    public var name: String
    public var mime: String
    public var size: UInt64

    public init(file: UUID, name: String, mime: String, size: UInt64) {
        self.file = file
        self.name = name
        self.mime = mime
        self.size = size
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        file = try reader.id("file")
        name = try reader.string("name")
        mime = try reader.string("mime")
        size = try reader.u64("size")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.id(file, "file")
        try writer.string(name, "name")
        try writer.string(mime, "mime")
        try writer.u64(size, "size")
    }
}

public struct PhoneDragTaken: LinkPayload {
    public static let type = LinkMessageType.phoneDragTaken
    public var display: UInt32
    public var files: UInt8
    public var text: Data

    public init(display: UInt32, files: UInt8, text: Data) {
        self.display = display
        self.files = files
        self.text = text
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        display = try reader.u32("display")
        files = try reader.u8("files")
        text = try reader.bytes("text")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(display, "display")
        try writer.u8(files, "files")
        try writer.bytes(text, "text")
    }
}

public struct ListRecents: LinkPayload {
    public static let type = LinkMessageType.listRecents
    public var request: UInt32
    public var most: UInt8

    public init(request: UInt32, most: UInt8) {
        self.request = request
        self.most = most
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        most = try reader.u8("most")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.u8(most, "most")
    }
}

public struct RecentFile: LinkPayload {
    public static let type = LinkMessageType.recentFile
    public var request: UInt32
    public var file: UUID
    public var name: String
    public var mime: String
    public var size: UInt64
    public var modifiedMs: UInt64

    public init(request: UInt32, file: UUID, name: String, mime: String, size: UInt64, modifiedMs: UInt64) {
        self.request = request
        self.file = file
        self.name = name
        self.mime = mime
        self.size = size
        self.modifiedMs = modifiedMs
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        file = try reader.id("file")
        name = try reader.string("name")
        mime = try reader.string("mime")
        size = try reader.u64("size")
        modifiedMs = try reader.u64("modifiedMs")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.id(file, "file")
        try writer.string(name, "name")
        try writer.string(mime, "mime")
        try writer.u64(size, "size")
        try writer.u64(modifiedMs, "modifiedMs")
    }
}

public struct RecentList: LinkPayload {
    public static let type = LinkMessageType.recentList
    public var request: UInt32
    public var outcome: TaskOutcome
    public var count: UInt8
    public var detail: String

    public init(request: UInt32, outcome: TaskOutcome, count: UInt8, detail: String) {
        self.request = request
        self.outcome = outcome
        self.count = count
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        outcome = try reader.enumeration("outcome")
        count = try reader.u8("count")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.enumeration(outcome, "outcome")
        try writer.u8(count, "count")
        try writer.string(detail, "detail")
    }
}

public struct GetThumbnail: LinkPayload {
    public static let type = LinkMessageType.getThumbnail
    public var request: UInt32
    public var file: UUID

    public init(request: UInt32, file: UUID) {
        self.request = request
        self.file = file
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        file = try reader.id("file")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.id(file, "file")
    }
}

public struct Thumbnail: LinkPayload {
    public static let type = LinkMessageType.thumbnail
    public var request: UInt32
    public var jpeg: Data

    public init(request: UInt32, jpeg: Data) {
        self.request = request
        self.jpeg = jpeg
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        jpeg = try reader.bytes("jpeg")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.bytes(jpeg, "jpeg")
    }
}

public struct WatchClipboard: LinkPayload {
    public static let type = LinkMessageType.watchClipboard
    public var on: Bool

    public init(on: Bool) {
        self.on = on
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        on = try reader.bool("on")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bool(on, "on")
    }
}

public struct SetClipboard: LinkPayload {
    public static let type = LinkMessageType.setClipboard
    public var text: Data
    public var html: Data
    public var files: UInt8

    public init(text: Data, html: Data, files: UInt8) {
        self.text = text
        self.html = html
        self.files = files
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        text = try reader.bytes("text")
        html = try reader.bytes("html")
        files = try reader.u8("files")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bytes(text, "text")
        try writer.bytes(html, "html")
        try writer.u8(files, "files")
    }
}

public struct PhoneClipboard: LinkPayload {
    public static let type = LinkMessageType.phoneClipboard
    public var text: Data
    public var html: Data
    public var files: UInt8

    public init(text: Data, html: Data, files: UInt8) {
        self.text = text
        self.html = html
        self.files = files
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        text = try reader.bytes("text")
        html = try reader.bytes("html")
        files = try reader.u8("files")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bytes(text, "text")
        try writer.bytes(html, "html")
        try writer.u8(files, "files")
    }
}

public struct ShowProgress: LinkPayload {
    public static let type = LinkMessageType.showProgress
    public var title: String
    public var toPhone: Bool
    public var done: UInt64
    public var total: UInt64

    public init(title: String, toPhone: Bool, done: UInt64, total: UInt64) {
        self.title = title
        self.toPhone = toPhone
        self.done = done
        self.total = total
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        title = try reader.string("title")
        toPhone = try reader.bool("toPhone")
        done = try reader.u64("done")
        total = try reader.u64("total")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.string(title, "title")
        try writer.bool(toPhone, "toPhone")
        try writer.u64(done, "done")
        try writer.u64(total, "total")
    }
}

public struct ShowSaved: LinkPayload {
    public static let type = LinkMessageType.showSaved
    public var display: UInt32
    public var name: String
    public var mime: String
    public var share: Bool

    public init(display: UInt32, name: String, mime: String, share: Bool) {
        self.display = display
        self.name = name
        self.mime = mime
        self.share = share
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        display = try reader.u32("display")
        name = try reader.string("name")
        mime = try reader.string("mime")
        share = try reader.bool("share")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(display, "display")
        try writer.string(name, "name")
        try writer.string(mime, "mime")
        try writer.bool(share, "share")
    }
}

public struct ShowDownloads: LinkPayload {
    public static let type = LinkMessageType.showDownloads
    public var display: UInt32

    public init(display: UInt32) {
        self.display = display
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        display = try reader.u32("display")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(display, "display")
    }
}

public struct GetQuickSettings: LinkPayload {
    public static let type = LinkMessageType.getQuickSettings

    public init() {}

    public init(from reader: inout PayloadReader) {}

    public func write(to writer: inout PayloadWriter) {}
}

public struct QuickSettingsState: LinkPayload {
    public static let type = LinkMessageType.quickSettingsState
    public var wifi: UInt8
    public var bluetooth: UInt8
    public var doNotDisturb: UInt8
    public var flashlight: UInt8
    public var brightness: UInt8
    public var volume: UInt8

    public init(wifi: UInt8, bluetooth: UInt8, doNotDisturb: UInt8, flashlight: UInt8, brightness: UInt8, volume: UInt8) {
        self.wifi = wifi
        self.bluetooth = bluetooth
        self.doNotDisturb = doNotDisturb
        self.flashlight = flashlight
        self.brightness = brightness
        self.volume = volume
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        wifi = try reader.u8("wifi")
        bluetooth = try reader.u8("bluetooth")
        doNotDisturb = try reader.u8("doNotDisturb")
        flashlight = try reader.u8("flashlight")
        brightness = try reader.u8("brightness")
        volume = try reader.u8("volume")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u8(wifi, "wifi")
        try writer.u8(bluetooth, "bluetooth")
        try writer.u8(doNotDisturb, "doNotDisturb")
        try writer.u8(flashlight, "flashlight")
        try writer.u8(brightness, "brightness")
        try writer.u8(volume, "volume")
    }
}

public struct SetQuickSetting: LinkPayload {
    public static let type = LinkMessageType.setQuickSetting
    public var control: QuickControl
    public var value: UInt8

    public init(control: QuickControl, value: UInt8) {
        self.control = control
        self.value = value
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        control = try reader.enumeration("control")
        value = try reader.u8("value")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(control, "control")
        try writer.u8(value, "value")
    }
}

public struct WatchContinuity: LinkPayload {
    public static let type = LinkMessageType.watchContinuity
    public var on: Bool

    public init(on: Bool) {
        self.on = on
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        on = try reader.bool("on")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bool(on, "on")
    }
}

public struct PhoneNotification: LinkPayload {
    public static let type = LinkMessageType.phoneNotification
    public var key: String
    public var app: String
    public var appLabel: String
    public var title: String
    public var text: String
    public var timestampMs: UInt64
    public var kind: NotificationKind
    public var clearable: Bool
    public var replyLabel: String
    public var actions: String
    public var liveStatus: String
    public var progress: UInt8
    public var chronometerEndMs: UInt64
    public var accentColor: UInt32
    public var icon: Data
    public var redacted: Bool
    public var quiet: Bool

    public init(key: String, app: String, appLabel: String, title: String, text: String, timestampMs: UInt64, kind: NotificationKind, clearable: Bool, replyLabel: String, actions: String, liveStatus: String, progress: UInt8, chronometerEndMs: UInt64, accentColor: UInt32, icon: Data, redacted: Bool, quiet: Bool) {
        self.key = key
        self.app = app
        self.appLabel = appLabel
        self.title = title
        self.text = text
        self.timestampMs = timestampMs
        self.kind = kind
        self.clearable = clearable
        self.replyLabel = replyLabel
        self.actions = actions
        self.liveStatus = liveStatus
        self.progress = progress
        self.chronometerEndMs = chronometerEndMs
        self.accentColor = accentColor
        self.icon = icon
        self.redacted = redacted
        self.quiet = quiet
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        key = try reader.string("key")
        app = try reader.string("app")
        appLabel = try reader.string("appLabel")
        title = try reader.string("title")
        text = try reader.string("text")
        timestampMs = try reader.u64("timestampMs")
        kind = try reader.enumeration("kind")
        clearable = try reader.bool("clearable")
        replyLabel = try reader.string("replyLabel")
        actions = try reader.string("actions")
        liveStatus = try reader.string("liveStatus")
        progress = try reader.u8("progress")
        chronometerEndMs = try reader.u64("chronometerEndMs")
        accentColor = try reader.u32("accentColor")
        icon = try reader.bytes("icon")
        redacted = try reader.bool("redacted")
        quiet = try reader.bool("quiet")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.string(key, "key")
        try writer.string(app, "app")
        try writer.string(appLabel, "appLabel")
        try writer.string(title, "title")
        try writer.string(text, "text")
        try writer.u64(timestampMs, "timestampMs")
        try writer.enumeration(kind, "kind")
        try writer.bool(clearable, "clearable")
        try writer.string(replyLabel, "replyLabel")
        try writer.string(actions, "actions")
        try writer.string(liveStatus, "liveStatus")
        try writer.u8(progress, "progress")
        try writer.u64(chronometerEndMs, "chronometerEndMs")
        try writer.u32(accentColor, "accentColor")
        try writer.bytes(icon, "icon")
        try writer.bool(redacted, "redacted")
        try writer.bool(quiet, "quiet")
    }
}

public struct NotificationRemoved: LinkPayload {
    public static let type = LinkMessageType.notificationRemoved
    public var key: String

    public init(key: String) {
        self.key = key
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        key = try reader.string("key")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.string(key, "key")
    }
}

public struct NotificationReply: LinkPayload {
    public static let type = LinkMessageType.notificationReply
    public var key: String
    public var text: String

    public init(key: String, text: String) {
        self.key = key
        self.text = text
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        key = try reader.string("key")
        text = try reader.string("text")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.string(key, "key")
        try writer.string(text, "text")
    }
}

public struct NotificationAction: LinkPayload {
    public static let type = LinkMessageType.notificationAction
    public var key: String
    public var index: UInt8

    public init(key: String, index: UInt8) {
        self.key = key
        self.index = index
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        key = try reader.string("key")
        index = try reader.u8("index")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.string(key, "key")
        try writer.u8(index, "index")
    }
}

public struct DismissNotification: LinkPayload {
    public static let type = LinkMessageType.dismissNotification
    public var key: String

    public init(key: String) {
        self.key = key
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        key = try reader.string("key")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.string(key, "key")
    }
}

public struct OpenNotification: LinkPayload {
    public static let type = LinkMessageType.openNotification
    public var key: String
    public var display: UInt32

    public init(key: String, display: UInt32) {
        self.key = key
        self.display = display
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        key = try reader.string("key")
        display = try reader.u32("display")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.string(key, "key")
        try writer.u32(display, "display")
    }
}

public struct NowPlaying: LinkPayload {
    public static let type = LinkMessageType.nowPlaying
    public var active: Bool
    public var playing: Bool
    public var app: String
    public var appLabel: String
    public var title: String
    public var artist: String
    public var album: String
    public var durationMs: UInt64
    public var positionMs: UInt64
    public var artwork: Data

    public init(active: Bool, playing: Bool, app: String, appLabel: String, title: String, artist: String, album: String, durationMs: UInt64, positionMs: UInt64, artwork: Data) {
        self.active = active
        self.playing = playing
        self.app = app
        self.appLabel = appLabel
        self.title = title
        self.artist = artist
        self.album = album
        self.durationMs = durationMs
        self.positionMs = positionMs
        self.artwork = artwork
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        active = try reader.bool("active")
        playing = try reader.bool("playing")
        app = try reader.string("app")
        appLabel = try reader.string("appLabel")
        title = try reader.string("title")
        artist = try reader.string("artist")
        album = try reader.string("album")
        durationMs = try reader.u64("durationMs")
        positionMs = try reader.u64("positionMs")
        artwork = try reader.bytes("artwork")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bool(active, "active")
        try writer.bool(playing, "playing")
        try writer.string(app, "app")
        try writer.string(appLabel, "appLabel")
        try writer.string(title, "title")
        try writer.string(artist, "artist")
        try writer.string(album, "album")
        try writer.u64(durationMs, "durationMs")
        try writer.u64(positionMs, "positionMs")
        try writer.bytes(artwork, "artwork")
    }
}

public struct MediaCommand: LinkPayload {
    public static let type = LinkMessageType.mediaCommand
    public var action: MediaAction

    public init(action: MediaAction) {
        self.action = action
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        action = try reader.enumeration("action")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(action, "action")
    }
}

public struct CallCommand: LinkPayload {
    public static let type = LinkMessageType.callCommand
    public var key: String
    public var action: CallAction

    public init(key: String, action: CallAction) {
        self.key = key
        self.action = action
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        key = try reader.string("key")
        action = try reader.enumeration("action")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.string(key, "key")
        try writer.enumeration(action, "action")
    }
}

public struct AnswerCall: LinkPayload {
    public static let type = LinkMessageType.answerCall
    public var key: String

    public init(key: String) {
        self.key = key
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        key = try reader.string("key")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.string(key, "key")
    }
}

public struct HangUpCall: LinkPayload {
    public static let type = LinkMessageType.hangUpCall
    public var key: String

    public init(key: String) {
        self.key = key
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        key = try reader.string("key")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.string(key, "key")
    }
}

public struct CallState: LinkPayload {
    public static let type = LinkMessageType.callState
    public var phase: CallPhase

    public init(phase: CallPhase) {
        self.phase = phase
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        phase = try reader.enumeration("phase")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(phase, "phase")
    }
}

public struct CallerVoice: LinkPayload {
    public static let type = LinkMessageType.callerVoice
    public var pcm: Data

    public init(pcm: Data) {
        self.pcm = pcm
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        pcm = try reader.bytes("pcm")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bytes(pcm, "pcm")
    }
}

public struct MacVoice: LinkPayload {
    public static let type = LinkMessageType.macVoice
    public var pcm: Data

    public init(pcm: Data) {
        self.pcm = pcm
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        pcm = try reader.bytes("pcm")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bytes(pcm, "pcm")
    }
}

public struct SeekMedia: LinkPayload {
    public static let type = LinkMessageType.seekMedia
    public var positionMs: UInt64

    public init(positionMs: UInt64) {
        self.positionMs = positionMs
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        positionMs = try reader.u64("positionMs")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u64(positionMs, "positionMs")
    }
}

public struct AboutMac: LinkPayload {
    public static let type = LinkMessageType.aboutMac
    public var name: String

    public init(name: String) {
        self.name = name
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        name = try reader.string("name")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.string(name, "name")
    }
}

public struct PhoneGives: LinkPayload {
    public static let type = LinkMessageType.phoneGives
    public var files: UInt8
    public var text: Data

    public init(files: UInt8, text: Data) {
        self.files = files
        self.text = text
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        files = try reader.u8("files")
        text = try reader.bytes("text")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u8(files, "files")
        try writer.bytes(text, "text")
    }
}

public struct PhoneForgets: LinkPayload {
    public static let type = LinkMessageType.phoneForgets

    public init() {}

    public init(from reader: inout PayloadReader) {}

    public func write(to writer: inout PayloadWriter) {}
}

public struct OpenTransfer: LinkPayload {
    public static let type = LinkMessageType.openTransfer
    public var transfer: UUID

    public init(transfer: UUID) {
        self.transfer = transfer
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        transfer = try reader.id("transfer")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.id(transfer, "transfer")
    }
}

public struct TransferOpened: LinkPayload {
    public static let type = LinkMessageType.transferOpened
    public var resumed: Bool
    public var savedName: String

    public init(resumed: Bool, savedName: String) {
        self.resumed = resumed
        self.savedName = savedName
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        resumed = try reader.bool("resumed")
        savedName = try reader.string("savedName")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bool(resumed, "resumed")
        try writer.string(savedName, "savedName")
    }
}

public struct OfferFile: LinkPayload {
    public static let type = LinkMessageType.offerFile
    public var request: UInt32
    public var path: String
    public var size: UInt64
    public var modifiedMs: UInt64

    public init(request: UInt32, path: String, size: UInt64, modifiedMs: UInt64) {
        self.request = request
        self.path = path
        self.size = size
        self.modifiedMs = modifiedMs
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        path = try reader.string("path")
        size = try reader.u64("size")
        modifiedMs = try reader.u64("modifiedMs")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.string(path, "path")
        try writer.u64(size, "size")
        try writer.u64(modifiedMs, "modifiedMs")
    }
}

public struct FileHeld: LinkPayload {
    public static let type = LinkMessageType.fileHeld
    public var request: UInt32
    public var complete: Bool
    public var hashes: Data

    public init(request: UInt32, complete: Bool, hashes: Data) {
        self.request = request
        self.complete = complete
        self.hashes = hashes
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        complete = try reader.bool("complete")
        hashes = try reader.bytes("hashes")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.bool(complete, "complete")
        try writer.bytes(hashes, "hashes")
    }
}

public struct FileBlock: LinkPayload {
    public static let type = LinkMessageType.fileBlock
    public var request: UInt32
    public var index: UInt32
    public var hash: Data
    public var data: Data

    public init(request: UInt32, index: UInt32, hash: Data, data: Data) {
        self.request = request
        self.index = index
        self.hash = hash
        self.data = data
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        index = try reader.u32("index")
        hash = try reader.bytes("hash")
        data = try reader.bytes("data")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.u32(index, "index")
        try writer.bytes(hash, "hash")
        try writer.bytes(data, "data")
    }
}

public struct BlockSaved: LinkPayload {
    public static let type = LinkMessageType.blockSaved
    public var request: UInt32
    public var index: UInt32

    public init(request: UInt32, index: UInt32) {
        self.request = request
        self.index = index
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        index = try reader.u32("index")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.u32(index, "index")
    }
}

public struct FinishFile: LinkPayload {
    public static let type = LinkMessageType.finishFile
    public var request: UInt32

    public init(request: UInt32) {
        self.request = request
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
    }
}

public struct MakeFolder: LinkPayload {
    public static let type = LinkMessageType.makeFolder
    public var request: UInt32
    public var path: String

    public init(request: UInt32, path: String) {
        self.request = request
        self.path = path
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        path = try reader.string("path")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.string(path, "path")
    }
}

public struct FileResult: LinkPayload {
    public static let type = LinkMessageType.fileResult
    public var request: UInt32
    public var outcome: FileOutcome
    public var detail: String

    public init(request: UInt32, outcome: FileOutcome, detail: String) {
        self.request = request
        self.outcome = outcome
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        request = try reader.u32("request")
        outcome = try reader.enumeration("outcome")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(request, "request")
        try writer.enumeration(outcome, "outcome")
        try writer.string(detail, "detail")
    }
}

public struct FinishTransfer: LinkPayload {
    public static let type = LinkMessageType.finishTransfer
    public var files: UInt32

    public init(files: UInt32) {
        self.files = files
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        files = try reader.u32("files")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u32(files, "files")
    }
}

public struct TransferFinished: LinkPayload {
    public static let type = LinkMessageType.transferFinished
    public var outcome: FileOutcome
    public var savedName: String
    public var detail: String

    public init(outcome: FileOutcome, savedName: String, detail: String) {
        self.outcome = outcome
        self.savedName = savedName
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        outcome = try reader.enumeration("outcome")
        savedName = try reader.string("savedName")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(outcome, "outcome")
        try writer.string(savedName, "savedName")
        try writer.string(detail, "detail")
    }
}

public struct DropTransfer: LinkPayload {
    public static let type = LinkMessageType.dropTransfer

    public init() {}

    public init(from reader: inout PayloadReader) {}

    public func write(to writer: inout PayloadWriter) {}
}

public struct OpenShared: LinkPayload {
    public static let type = LinkMessageType.openShared
    public var file: UUID

    public init(file: UUID) {
        self.file = file
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        file = try reader.id("file")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.id(file, "file")
    }
}

public struct FetchFile: LinkPayload {
    public static let type = LinkMessageType.fetchFile
    public var file: UUID
    public var offset: UInt64

    public init(file: UUID, offset: UInt64) {
        self.file = file
        self.offset = offset
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        file = try reader.id("file")
        offset = try reader.u64("offset")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.id(file, "file")
        try writer.u64(offset, "offset")
    }
}

public struct FetchStarted: LinkPayload {
    public static let type = LinkMessageType.fetchStarted
    public var offset: UInt64

    public init(offset: UInt64) {
        self.offset = offset
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        offset = try reader.u64("offset")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.u64(offset, "offset")
    }
}

public struct FetchData: LinkPayload {
    public static let type = LinkMessageType.fetchData
    public var data: Data

    public init(data: Data) {
        self.data = data
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        data = try reader.bytes("data")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.bytes(data, "data")
    }
}

public struct FetchEnded: LinkPayload {
    public static let type = LinkMessageType.fetchEnded
    public var outcome: FileOutcome
    public var hash: Data
    public var detail: String

    public init(outcome: FileOutcome, hash: Data, detail: String) {
        self.outcome = outcome
        self.hash = hash
        self.detail = detail
    }

    public init(from reader: inout PayloadReader) throws(LinkError) {
        outcome = try reader.enumeration("outcome")
        hash = try reader.bytes("hash")
        detail = try reader.string("detail")
    }

    public func write(to writer: inout PayloadWriter) throws(LinkError) {
        try writer.enumeration(outcome, "outcome")
        try writer.bytes(hash, "hash")
        try writer.string(detail, "detail")
    }
}
