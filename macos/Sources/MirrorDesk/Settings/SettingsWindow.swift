import AppKit
import SwiftUI

/// The Dock app's settings: one tab for each group. A control writes to the user defaults, where the parts read it, or
/// asks the Dock app.
@MainActor
enum SettingsWindow {
    enum Pane: CaseIterable {
        case general, phone, motion, scrolling, sharing, notifications, privacy, advanced

        var title: String {
            switch self {
            case .general: words("General")
            case .phone: words("Phone")
            case .motion: words("Motion & Glass")
            case .scrolling: words("Trackpad")
            case .sharing: words("Files & Clipboard")
            case .notifications: words("Notifications")
            case .privacy: words("Privacy")
            case .advanced: words("Advanced")
            }
        }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .phone: "smartphone"
            case .motion: "sparkles"
            case .scrolling: "rectangle.and.hand.point.up.left"
            case .sharing: "doc.on.clipboard"
            case .notifications: "bell.badge"
            case .privacy: "hand.raised"
            case .advanced: "wrench.and.screwdriver"
            }
        }

        @MainActor @ViewBuilder func view(_ model: DockModel) -> some View {
            switch self {
            case .general: GeneralPane(model: model)
            case .phone: PhonePane(model: model)
            case .motion: MotionPane()
            case .scrolling: ScrollPane()
            case .sharing: SharingPane(model: model)
            case .notifications: NotificationsPane(preferences: model.dock?.desk.continuity.preferences ?? ContinuityPreferences())
            case .privacy: PrivacyPane()
            case .advanced: AdvancedPane(model: model)
            }
        }
    }

    static func make(_ model: DockModel) -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        for pane in Pane.allCases {
            let content = NSHostingController(rootView: AnyView(pane.view(model)))
            content.sizingOptions = .preferredContentSize
            content.title = pane.title
            let item = NSTabViewItem(viewController: content)
            (item.label, item.image) = (pane.title, NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil))
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

extension View {
    /// All panes have one width, with room for the names of all tabs, so only the height changes from tab to tab.
    func settingsPane() -> some View {
        formStyle(.grouped).scrollDisabled(true).frame(width: 660).fixedSize(horizontal: false, vertical: true)
    }
}

/// The small text under a group.
struct SettingsNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}
