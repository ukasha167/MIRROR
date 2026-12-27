import AppIntents
import Foundation
import MirrorLink

/// Connects `AppIntents` Shortcuts actions to the live `DockController` (and test doubles).
@MainActor
public final class MirrorShortcutBridge {
    public static let shared = MirrorShortcutBridge()

    var showPhone: () -> Void = {}
    var openApp: (HomeAppId) -> Void = { _ in }
    var sendFiles: ([URL]) -> Bool = { _ in false }
    var toggleSetting: (QuickControl) -> Bool = { _ in false }
    var batteryStatus: () -> (phone: String?, battery: Int?, charging: Bool) = { (nil, nil, false) }
    var homeStore: () -> HomeStore = { .standard }

    private init() {}
}

/// A phone app exposed to Apple Shortcuts via `AppIntents`.
public struct PhoneAppEntity: AppEntity, Equatable, Sendable {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Phone App")
    public static let defaultQuery = PhoneAppQuery()

    public let id: String
    public let name: String
    public let component: String
    public let profile: UInt32

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(packageName)")
    }

    public var packageName: String {
        component.split(separator: "/").first.map(String.init) ?? component
    }

    init(info: HomeAppInfo) {
        id = SpotlightIndexer.identifier(for: info.id)
        name = info.label
        component = info.id.component
        profile = info.id.profile
    }

    init(id: String, name: String, component: String, profile: UInt32) {
        self.id = id
        self.name = name
        self.component = component
        self.profile = profile
    }
}

public struct PhoneAppQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [String]) async throws -> [PhoneAppEntity] {
        let wanted = Set(identifiers)
        return await allApps().filter { wanted.contains($0.id) }
    }

    public func entities(matching string: String) async throws -> [PhoneAppEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let apps = await allApps()
        guard !needle.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedCaseInsensitiveContains(needle) || $0.packageName.localizedCaseInsensitiveContains(needle)
        }
    }

    public func suggestedEntities() async throws -> [PhoneAppEntity] {
        await allApps()
    }

    @MainActor
    private func allApps() -> [PhoneAppEntity] {
        MirrorShortcutBridge.shared.homeStore().loadApps().sortedByName().map(PhoneAppEntity.init)
    }
}

public enum PhoneSettingOption: String, AppEnum, Sendable {
    case wifi
    case bluetooth
    case doNotDisturb
    case flashlight

    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Phone Setting")
    public static let caseDisplayRepresentations: [PhoneSettingOption: DisplayRepresentation] = [
        .wifi: "Wi-Fi",
        .bluetooth: "Bluetooth",
        .doNotDisturb: "Do Not Disturb",
        .flashlight: "Flashlight",
    ]

    var quickControl: QuickControl {
        switch self {
        case .wifi: .wifi
        case .bluetooth: .bluetooth
        case .doNotDisturb: .doNotDisturb
        case .flashlight: .flashlight
        }
    }
}

public struct ShowPhoneIntent: AppIntent {
    public static let title: LocalizedStringResource = "Show Phone"
    public static let description = IntentDescription("Opens your paired Android phone in Mirror.")
    public static let openAppWhenRun = true

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        MirrorShortcutBridge.shared.showPhone()
        return .result()
    }
}

public struct OpenPhoneAppIntent: AppIntent {
    public static let title: LocalizedStringResource = "Open Phone App"
    public static let description = IntentDescription("Opens an app from your paired Android phone in Mirror.")
    public static let openAppWhenRun = true

    @Parameter(title: "App")
    public var app: PhoneAppEntity

    public init() {}

    public init(app: PhoneAppEntity) {
        self.app = app
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        MirrorShortcutBridge.shared.openApp(HomeAppId(component: app.component, profile: app.profile))
        return .result()
    }
}

public struct SendFilesToPhoneIntent: AppIntent {
    public static let title: LocalizedStringResource = "Send Files to Phone"
    public static let description = IntentDescription("Sends files to the Download folder of your paired Android phone.")

    @Parameter(title: "Files")
    public var files: [IntentFile]

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let urls = files.compactMap(\.fileURL)
        guard !urls.isEmpty else {
            return .result(dialog: IntentDialog(stringLiteral: words("Choose at least one file to send.")))
        }
        let started = MirrorShortcutBridge.shared.sendFiles(urls)
        let message = started
            ? words("Sending \(urls.count) files to your phone.")
            : words("Connect your phone in Mirror before sending files.")
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

public struct TogglePhoneSettingIntent: AppIntent {
    public static let title: LocalizedStringResource = "Toggle Phone Setting"
    public static let description = IntentDescription("Toggles Wi-Fi, Bluetooth, Do Not Disturb or Flashlight on your paired phone.")

    @Parameter(title: "Setting")
    public var setting: PhoneSettingOption

    public init() {}

    public init(setting: PhoneSettingOption) {
        self.setting = setting
    }

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let sent = MirrorShortcutBridge.shared.toggleSetting(setting.quickControl)
        let message = sent
            ? words("Updated phone setting.")
            : words("Open your phone in Mirror to change quick settings.")
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

public struct GetPhoneBatteryIntent: AppIntent {
    public static let title: LocalizedStringResource = "Get Phone Battery"
    public static let description = IntentDescription("Returns the battery percentage of your paired Android phone.")

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let info = MirrorShortcutBridge.shared.batteryStatus()
        guard let battery = info.battery else {
            return .result(value: -1, dialog: IntentDialog(stringLiteral: words("Phone battery is currently unavailable.")))
        }
        let name = info.phone ?? "Mirror"
        let dialog = info.charging
            ? words("\(name) battery is at \(battery)%, charging.")
            : words("\(name) battery is at \(battery)%.")
        return .result(value: battery, dialog: IntentDialog(stringLiteral: dialog))
    }
}

public struct MirrorAppShortcuts: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ShowPhoneIntent(),
            phrases: ["Show my phone in \(.applicationName)", "Open \(.applicationName)"],
            shortTitle: "Show Phone",
            systemImageName: "smartphone"
        )
        AppShortcut(
            intent: GetPhoneBatteryIntent(),
            phrases: ["Check phone battery in \(.applicationName)", "What is my phone battery in \(.applicationName)"],
            shortTitle: "Phone Battery",
            systemImageName: "battery.100percent"
        )
    }
}
