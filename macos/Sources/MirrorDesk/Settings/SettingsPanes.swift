import MirrorRenderer
import SwiftUI

struct GeneralPane: View {
    @ObservedObject var model: DockModel
    @AppStorage(StatusItem.key) private var showsStatusItem = true

    var body: some View {
        Form {
            Section {
                Toggle("Show Mirror in the menu bar", isOn: $showsStatusItem)
            } footer: {
                SettingsNote("Click it for the phone's battery, moving files and recent files.")
            }
            Section {
                Toggle("Always show the toolbar", isOn: Binding(get: { model.facts.keepsToolbar }, set: { model.dock?.keepsToolbar = $0 }))
            } footer: {
                SettingsNote("Otherwise it comes when the pointer is near the top of the phone.")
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
                    TextField("Name", text: $name, prompt: Text(model.facts.model ?? phone)).onSubmit(rename)
                    LabeledContent("Status", value: model.facts.state)
                } footer: {
                    SettingsNote("The name is for this Mac only. Leave it empty to use the phone's own.")
                }
            } else {
                Section { Text("No phone is paired. Connect one with a USB cable.") }
            }
            Section {
                LabeledContent("Wi-Fi") {
                    Button("Use Wi-Fi on This Network") { model.dock?.desk.approveNetwork() }.disabled(!model.facts.canApproveNetwork)
                }
                LabeledContent("Pairing") {
                    HStack {
                        Button("Pair This Phone") { model.dock?.pair() }.disabled(!model.facts.canPair)
                        Button("Forget This Phone...", role: .destructive) { model.dock?.askToForget() }.disabled(model.facts.phone == nil)
                    }
                }
            } footer: {
                SettingsNote(model.facts.wifiNote ?? "Pairing and a new Wi-Fi network need the cable.")
            }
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
                Picker("Motion and glass", selection: $look) {
                    Text("Same as this Mac").tag(MotionSettings.mac)
                    Text("Always full").tag(MotionSettings.full)
                }
            } footer: {
                SettingsNote("macOS has Reduce Motion and Reduce Transparency in System Settings, under Accessibility. \"Always full\" ignores both in Mirror. "
                    + "The toolbar's glass is macOS's own and always follows them.")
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
                Toggle("Sync the clipboard", isOn: Binding(get: { model.facts.syncsClipboard }, set: { model.dock?.desk.clipboardEnabled = $0 }))
            } footer: {
                SettingsNote("What you copy on one side can be pasted on the other. Android allows it only while the phone is unlocked.")
            }
            Section {
                LabeledContent("Files from the phone") { Button("Show Downloads") { model.dock?.showReceivedFiles() } }
                LabeledContent("Quick Share", value: model.facts.quickShare)
            } footer: {
                SettingsNote("Files that you drop on the phone go to its Download folder.")
            }
        }
        .settingsPane()
    }
}

struct AdvancedPane: View {
    @ObservedObject var model: DockModel
    @State private var asks = false
    @State private var copied = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Bug report") {
                    Button(copied ? "Copied" : "Copy Details") {
                        model.dock?.copyDetails()
                        copied = true
                    }
                }
            } footer: {
                SettingsNote("Versions and the state of the connection. No serial number, address or network name.")
            }
            Section {
                LabeledContent("Settings") { Button("Reset Settings...") { asks = true } }
            } footer: {
                SettingsNote("The phone stays paired and keeps its name.")
            }
        }
        .settingsPane()
        .confirmationDialog("Reset all settings of Mirror?", isPresented: $asks) {
            Button("Reset", role: .destructive) { model.dock?.resetSettings() }
        } message: {
            Text("Every control in this window goes back to how it was at the first start.")
        }
    }
}
