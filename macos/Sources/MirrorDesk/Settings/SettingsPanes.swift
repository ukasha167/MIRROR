import MirrorRenderer
import SwiftUI

struct GeneralPane: View {
    @ObservedObject var model: DockModel
    @AppStorage(StatusItem.key) private var showsStatusItem = true

    var body: some View {
        Form {
            Section {
                Toggle(words("Show Mirror in the menu bar"), isOn: $showsStatusItem)
            } footer: {
                SettingsNote(words("Click it for the phone's battery, moving files and recent files."))
            }
            Section {
                Toggle(words("Always show the toolbar"), isOn: Binding(get: { model.facts.keepsToolbar }, set: { model.dock?.keepsToolbar = $0 }))
            } footer: {
                SettingsNote(words("Otherwise it comes when the pointer is near the top of the phone."))
            }
        }
        .settingsPane()
    }
}

struct PhonePane: View {
    @ObservedObject var model: DockModel
    @State private var name = ""

    var body: some View {
        Form {
            if let phone = model.facts.phone {
                Section {
                    TextField(words("Name"), text: $name, prompt: Text(model.facts.model ?? phone)).onSubmit(rename)
                    LabeledContent(words("Status"), value: model.facts.state)
                } footer: {
                    SettingsNote(words("The name is for this Mac only. Leave it empty to use the phone's own."))
                }
            } else {
                Section { Text(words("No phone is paired. Connect one with a USB cable.")) }
            }
            Section {
                LabeledContent(words("Wi-Fi")) {
                    Button(words("Use Wi-Fi on This Network")) { model.dock?.desk.approveNetwork() }.disabled(!model.facts.canApproveNetwork)
                }
                LabeledContent(words("Pairing")) {
                    HStack {
                        Button(words("Pair This Phone")) { model.dock?.pair() }.disabled(!model.facts.canPair)
                        Button(words("Forget This Phone..."), role: .destructive) { model.dock?.askToForget() }.disabled(model.facts.phone == nil)
                    }
                }
            } footer: {
                SettingsNote(model.facts.wifiNote ?? words("Pairing and a new Wi-Fi network need the cable."))
            }
            if model.facts.phone != nil { SessionSection(model: model) }
        }
        .settingsPane()
        .onAppear { name = model.facts.ownName ?? "" }
        .onChange(of: model.facts.ownName) { name = $1 ?? "" }
        .onDisappear(perform: rename)
    }

    private func rename() {
        if model.facts.phone != nil { model.dock?.connector.rename(name) }
    }
}

struct MotionPane: View {
    @AppStorage(MotionSettings.key) private var look = MotionSettings.mac

    var body: some View {
        Form {
            Section {
                Picker(words("Motion and glass"), selection: $look) {
                    Text(words("Same as this Mac")).tag(MotionSettings.mac)
                    Text(words("Always full")).tag(MotionSettings.full)
                }
            } footer: {
                SettingsNote(words("macOS has Reduce Motion and Reduce Transparency in System Settings, under Accessibility. \"Always full\" ignores both in Mirror.") + " "
                    + words("The toolbar's glass is macOS's own and always follows them."))
            }
        }
        .settingsPane()
        .onChange(of: look) { NotificationCenter.default.post(name: MotionSettings.didChange, object: nil) }
    }
}

struct SharingPane: View {
    @ObservedObject var model: DockModel

    var body: some View {
        Form {
            Section {
                Toggle(words("Sync the clipboard"), isOn: Binding(get: { model.facts.syncsClipboard }, set: { model.dock?.desk.clipboardEnabled = $0 }))
            } footer: {
                SettingsNote(words("What you copy on one side can be pasted on the other. Android allows it only while the phone is unlocked."))
            }
            Section {
                LabeledContent(words("Files from the phone")) { Button(words("Show Downloads")) { model.dock?.showReceivedFiles() } }
                LabeledContent(words("Quick Share"), value: model.facts.quickShare)
            } footer: {
                SettingsNote(words("Files that you drop on the phone go to its Download folder."))
            }
        }
        .settingsPane()
    }
}

struct PrivacyPane: View {
    @AppStorage(SessionAuthPolicy.key) private var policy = SessionAuthPolicy.everyTime.rawValue

    var body: some View {
        Form {
            Section {
                Picker(words("Require Touch ID or password"), selection: $policy) {
                    Text(words("Every time")).tag(SessionAuthPolicy.everyTime.rawValue)
                    Text(words("While this Mac is unlocked")).tag(SessionAuthPolicy.whileUnlocked.rawValue)
                }
            } footer: {
                SettingsNote(words("Mirror asks for Touch ID or your Mac password before showing the phone. Sessions end when this Mac locks or sleeps, and pause after 10 minutes without use."))
            }
        }
        .settingsPane()
        .onChange(of: policy) { NotificationCenter.default.post(name: SessionAuthPolicy.didChange, object: nil) }
    }
}

struct AdvancedPane: View {
    @ObservedObject var model: DockModel
    @State private var asks = false
    @State private var copied = false

    var body: some View {
        Form {
            Section {
                LabeledContent(words("Bug report")) {
                    Button(copied ? words("Copied") : words("Copy Details")) {
                        model.dock?.copyDetails()
                        copied = true
                    }
                }
            } footer: {
                SettingsNote(words("Versions and the state of the connection. No serial number, address or network name."))
            }
            Section {
                LabeledContent(words("Settings")) { Button(words("Reset Settings...")) { asks = true } }
            } footer: {
                SettingsNote(words("The phone stays paired and keeps its name."))
            }
        }
        .settingsPane()
        .confirmationDialog(words("Reset all settings of Mirror?"), isPresented: $asks) {
            Button(words("Reset"), role: .destructive) { model.dock?.resetSettings() }
        } message: {
            Text(words("Every control in this window goes back to how it was at the first start."))
        }
    }
}
