import AppKit
import Foundation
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
    nonisolated private static let copyOTPActionId = "mirror.copyOtp"
    nonisolated private static let openOnPhoneActionId = "mirror.openOnPhone"
    nonisolated private static let actionPrefix = "mirror.action."
    private static let iconFolder = FileManager.default.temporaryDirectory
        .appendingPathComponent("mirror-notif-icons", isDirectory: true)

    public var onResponse: ((NotificationUserResponse) -> Void)?
    private var requestedAuth = false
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
        center?.delegate = self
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
        if item.isRedacted && item.otp == nil {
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

        if let attachment = iconAttachment(for: item) {
            content.attachments = [attachment]
        }

        let request = UNNotificationRequest(identifier: Self.identifier(for: item.key), content: content, trigger: nil)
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
        if let otp = item.otp {
            actions.append(UNNotificationAction(
                identifier: Self.copyOTPActionId,
                title: words("Copy \(otp.code)"),
                options: []
            ))
        } else if item.isRedacted {
            actions.append(UNNotificationAction(
                identifier: Self.openOnPhoneActionId,
                title: words("Open on Phone"),
                options: []
            ))
        }
        if let reply = item.replyLabel {
            actions.append(UNTextInputNotificationAction(
                identifier: Self.replyActionId,
                title: reply,
                options: [],
                textInputButtonTitle: words("Send"),
                textInputPlaceholder: words("Reply...")
            ))
        }
        for (index, label) in item.actions.prefix(3).enumerated() {
            actions.append(UNNotificationAction(
                identifier: "\(Self.actionPrefix)\(index)",
                title: label,
                options: []
            ))
        }

        // With the code: it stands in the title of the copy button.
        let signature = ([item.replyLabel ?? "", item.otp?.code ?? "", item.isRedacted ? "redacted" : ""] + item.actions)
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

    private func iconAttachment(for item: PhoneNoticeItem) -> UNNotificationAttachment? {
        guard !item.icon.isEmpty else { return nil }
        do {
            try FileManager.default.createDirectory(at: Self.iconFolder, withIntermediateDirectories: true)
            let url = Self.iconFolder.appendingPathComponent("\(UUID().uuidString).png")
            try item.icon.write(to: url, options: .atomic)
            return try UNNotificationAttachment(identifier: "icon", url: url, options: nil)
        } catch {
            return nil
        }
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
        let key = info[Self.keyField] as? String ?? ""
        let app = info[Self.appField] as? String ?? ""
        let otp = info[Self.otpField] as? String
        let actionId = response.actionIdentifier
        let replyText = (response as? UNTextInputNotificationResponse)?.userText

        await MainActor.run {
            guard !key.isEmpty else { return }
            switch actionId {
            case UNNotificationDefaultActionIdentifier:
                onResponse?(.open(key: key, app: app))
            case UNNotificationDismissActionIdentifier:
                onResponse?(.dismiss(key: key))
            case Self.replyActionId:
                if let text = replyText, !text.isEmpty { onResponse?(.reply(key: key, text: text)) }
            case Self.copyOTPActionId:
                if let otp { onResponse?(.copyOTP(code: otp)) }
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
