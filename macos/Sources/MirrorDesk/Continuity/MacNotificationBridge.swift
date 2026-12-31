import AppKit
import Foundation
import Intents
import UserNotifications

/// User action taken on a delivered macOS notification.
public enum NotificationUserResponse: Equatable, Sendable {
    case open(key: String, app: String)
    case reply(key: String, text: String)
    case action(key: String, index: Int)
    case dismiss(key: String)
    case copyOTP(code: String)
    case openOnPhone(key: String)
}

/// Abstracts `UNUserNotificationCenter` so unit tests run without an app bundle or macOS notification daemon.
@MainActor
public protocol NotificationDelivery: AnyObject {
    var onResponse: ((NotificationUserResponse) -> Void)? { get set }
    func requestAuthorizationIfNeeded()
    /// `quietly`: in Notification Center only, without a banner or a sound.
    func deliver(_ item: PhoneNoticeItem, quietly: Bool)
    func remove(key: String)
    /// Takes away what an earlier run or connection left.
    func keepOnly(_ keys: Set<String>)
    func removeAll()
}

/// Real `UNUserNotificationCenter` bridge with inline reply, custom actions, app icon attachments,
/// two-way dismiss, OTP copy action, and macOS Focus mode respect.
@MainActor
public final class SystemNotificationDelivery: NSObject, NotificationDelivery, UNUserNotificationCenterDelegate {
    nonisolated private static let idPrefix = "mirror.notif."
    nonisolated private static let keyField = "mirror.key"
    nonisolated private static let appField = "mirror.app"
    nonisolated private static let otpField = "mirror.otp"
    nonisolated private static let replyActionId = "mirror.reply"
    nonisolated private static let openOnPhoneActionId = "mirror.openOnPhone"
    nonisolated private static let actionPrefix = "mirror.action."

    public var onResponse: ((NotificationUserResponse) -> Void)?
    private var requestedAuth = false
    /// The app that was in front before Mirror.
    private var left: (app: NSRunningApplication, at: Date)?
    private var categories: [String: UNNotificationCategory] = [:]

    private var center: UNUserNotificationCenter? {
        // UNUserNotificationCenter throws an Objective-C exception when run from an unbundled test/CLI binary.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return UNUserNotificationCenter.current()
    }

    /// The user said no to macOS's question, or chose "None" in System Settings. False before the question.
    static func isHiddenByMac() async -> Bool {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return false }
        let now = await UNUserNotificationCenter.current().notificationSettings()
        return now.authorizationStatus == .denied || (now.authorizationStatus == .authorized && now.alertStyle == .none)
    }

    static func openSystemSettings() {
        let page = "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")"
        if let url = URL(string: page) { NSWorkspace.shared.open(url) }
    }

    public override init() {
        super.init()
        guard let center else { return }
        center.delegate = self
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let app, app != .current else { return }
            MainActor.assumeIsolated { self?.left = (app, Date()) }
        }
    }

    /// macOS brings Mirror to the front for each click on its notification. The code goes into the app where the user was.
    private func giveFocusBack() {
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard NSApp.isActive, let left, Date().timeIntervalSince(left.at) < 1.5 else { return }
            NSApp.yieldActivation(to: left.app)
            left.app.activate(from: .current)
        }
    }

    public func requestAuthorizationIfNeeded() {
        guard !requestedAuth, let center else { return }
        requestedAuth = true
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    public func deliver(_ item: PhoneNoticeItem, quietly: Bool) {
        guard let center else { return }
        requestAuthorizationIfNeeded()

        let categoryId = registerCategory(for: item, in: center)
        let content = UNMutableNotificationContent()
        content.title = item.title.isEmpty ? item.appLabel : item.title
        content.subtitle = item.title.isEmpty ? "" : item.appLabel
        if let otp = item.otp {
            content.title = OTPPanelCard.grouped(otp.code)
            content.subtitle = item.title.isEmpty ? item.appLabel : item.title
            content.body = words("Click to copy the code")
        } else if item.isRedacted {
            content.body = words("Sensitive notification content hidden. Open on your phone to view.")
        } else {
            content.body = item.text
        }
        content.sound = quietly ? nil : .default
        content.categoryIdentifier = categoryId
        content.threadIdentifier = item.app
        // macOS Focus modes honor `.active`; OTP codes use `.timeSensitive` so 2FA is not missed.
        content.interruptionLevel = quietly ? .passive : item.otp != nil ? .timeSensitive : .active

        var info: [AnyHashable: Any] = [Self.keyField: item.key, Self.appField: item.app]
        if let otp = item.otp { info[Self.otpField] = otp.code }
        content.userInfo = info

        let request = UNNotificationRequest(identifier: Self.identifier(for: item.key), content: Self.withIcon(of: item, content), trigger: nil)
        center.add(request)
    }

    public func remove(key: String) {
        guard let center else { return }
        let id = Self.identifier(for: key)
        center.removeDeliveredNotifications(withIdentifiers: [id])
        center.removePendingNotificationRequests(withIdentifiers: [id])
    }

    public func keepOnly(_ keys: Set<String>) {
        guard let center else { return }
        let kept = Set(keys.map(Self.identifier(for:)))
        center.getDeliveredNotifications { delivered in
            let gone = delivered.map(\.request.identifier).filter { $0.hasPrefix(Self.idPrefix) && !kept.contains($0) }
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: gone)
        }
    }

    public func removeAll() {
        guard let center else { return }
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
    }

    private func registerCategory(for item: PhoneNoticeItem, in center: UNUserNotificationCenter) -> String {
        var actions: [UNNotificationAction] = []
        if item.isRedacted {
            actions.append(UNNotificationAction(
                identifier: Self.openOnPhoneActionId,
                title: words("Open on Phone"),
                options: []
            ))
        }
        // The click copies the code, so nothing else is offered.
        let isCode = item.otp != nil
        if let reply = item.replyLabel, !isCode {
            actions.append(UNTextInputNotificationAction(
                identifier: Self.replyActionId,
                title: reply,
                options: [],
                textInputButtonTitle: words("Send"),
                textInputPlaceholder: words("Reply...")
            ))
        }
        for (index, label) in item.actions.prefix(isCode ? 0 : 3).enumerated() {
            actions.append(UNNotificationAction(
                identifier: "\(Self.actionPrefix)\(index)",
                title: label,
                options: []
            ))
        }

        let signature = ([item.replyLabel ?? "", item.isRedacted ? "redacted" : "", isCode ? "code" : ""] + item.actions)
            .joined(separator: "|")
        let categoryId = "mirror.cat.\(signature.hashValue)"
        if categories[categoryId] == nil {
            let category = UNNotificationCategory(
                identifier: categoryId,
                actions: actions,
                intentIdentifiers: [],
                options: [.customDismissAction]
            )
            categories[categoryId] = category
            center.setNotificationCategories(Set(categories.values))
        }
        return categoryId
    }

    /// macOS draws the app's own icon on each notification, but for a message it draws the sender. So the phone's app
    /// is the sender, with its icon.
    private static func withIcon(of item: PhoneNoticeItem, _ content: UNMutableNotificationContent) -> UNNotificationContent {
        guard !item.icon.isEmpty else { return content }
        let sender = INPerson(
            personHandle: INPersonHandle(value: item.app, type: .unknown), nameComponents: nil, displayName: content.title,
            image: INImage(imageData: item.icon), contactIdentifier: nil, customIdentifier: item.app)
        let message = INSendMessageIntent(
            recipients: nil, outgoingMessageType: .outgoingMessageText, content: content.body, speakableGroupName: nil,
            conversationIdentifier: item.app, serviceName: nil, sender: sender, attachments: nil)
        return (try? content.updating(from: message)) ?? content
    }

    private static func identifier(for key: String) -> String { idPrefix + key }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        notification.request.content.interruptionLevel == .passive ? [.list] : [.banner, .list, .sound]
    }

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        let gift = GiftNotice.click(on: info)
        if gift != .nothing, response.actionIdentifier == UNNotificationDefaultActionIdentifier { return await GiftNotice.follow(gift) }
        let key = info[Self.keyField] as? String ?? ""
        let app = info[Self.appField] as? String ?? ""
        let otp = info[Self.otpField] as? String
        let actionId = response.actionIdentifier
        let replyText = (response as? UNTextInputNotificationResponse)?.userText

        await MainActor.run {
            guard !key.isEmpty else { return }
            switch actionId {
            case UNNotificationDefaultActionIdentifier:
                if let otp {
                    onResponse?(.copyOTP(code: otp))
                    giveFocusBack()
                } else {
                    onResponse?(.open(key: key, app: app))
                }
            case UNNotificationDismissActionIdentifier:
                onResponse?(.dismiss(key: key))
            case Self.replyActionId:
                if let text = replyText, !text.isEmpty { onResponse?(.reply(key: key, text: text)) }
            case Self.openOnPhoneActionId:
                onResponse?(.openOnPhone(key: key))
            default:
                if actionId.hasPrefix(Self.actionPrefix),
                   let index = Int(actionId.dropFirst(Self.actionPrefix.count)) {
                    onResponse?(.action(key: key, index: index))
                }
            }
        }
    }
}
