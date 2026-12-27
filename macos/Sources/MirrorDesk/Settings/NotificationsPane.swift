import AppKit
import SwiftUI
import UserNotifications

/// Settings > Notifications tab: master continuity toggles and per-app switches grouped by most frequent.
struct NotificationsPane: View {
    @ObservedObject var preferences: ContinuityPreferences
    /// macOS takes every notification and shows none.
    @State private var isHiddenByMac = false

    var body: some View {
        Form {
            if isHiddenByMac {
                Section {
                    LabeledContent {
                        Button(words("Open System Settings")) { SystemNotificationDelivery.openSystemSettings() }
                    } label: {
                        Label(words("macOS shows no banners from Mirror."), systemImage: "exclamationmark.triangle.fill")
                    }
                } footer: {
                    SettingsNote(words("Phone notifications arrive, but macOS keeps them out of sight. Choose Banners for Mirror in System Settings."))
                }
            }

            Section {
                Toggle(words("Show phone notifications on this Mac"), isOn: $preferences.notificationsEnabled)
            } footer: {
                SettingsNote(words("Phone notifications appear with inline reply, actions and two-way dismiss. macOS Focus modes apply."))
            }

            Section {
                Toggle(words("One-time code copy helper"), isOn: $preferences.otpHelperEnabled)
                Toggle(words("Incoming call banner"), isOn: $preferences.callBannerEnabled)
                Toggle(words("Ring for incoming calls"), isOn: $preferences.callRingEnabled)
                    .disabled(!preferences.callBannerEnabled)
                Toggle(words("Live Updates in the menu bar"), isOn: $preferences.liveUpdatesEnabled)
                Toggle(words("Now Playing and media keys"), isOn: $preferences.nowPlayingEnabled)
            } footer: {
                SettingsNote(words("If Android hides a one-time code, Mirror offers Open on Phone instead."))
            }

            Section {
                let apps = preferences.sortedApps
                if apps.isEmpty {
                    Text(words("Apps appear here as notifications arrive from your phone."))
                        .foregroundStyle(.secondary)
                } else {
                    HStack {
                        Text(words("Most frequent apps"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(words("Allow All")) { preferences.allowAll() }
                            .controlSize(.small)
                        Button(words("Mute All")) { preferences.muteAll() }
                            .controlSize(.small)
                    }
                    ForEach(apps.prefix(12)) { app in
                        Toggle(isOn: Binding(
                            get: { !app.isMuted },
                            set: { preferences.setAllowed($0, for: app.packageName) }
                        )) {
                            HStack(spacing: 8) {
                                Text(app.label).lineLimit(1)
                                Spacer()
                                Text("\(app.count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.08), in: Capsule())
                            }
                        }
                        .disabled(!preferences.notificationsEnabled)
                    }
                }
            }
        }
        .settingsPane()
        .task { isHiddenByMac = await SystemNotificationDelivery.isHiddenByMac() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { isHiddenByMac = await SystemNotificationDelivery.isHiddenByMac() }
        }
    }
}
