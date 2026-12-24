import SwiftUI
import AppKit
import MirrorDesk

@main
struct MirrorMainApp: App {
    @StateObject private var desk = DeskController()

    init() {
        // Menu bar only: no Dock icon, no main window.
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra {
            DeskMenu(desk: desk)
        } label: {
            // While a file goes to the phone, the menu bar shows how far it has got.
            if let badge = desk.transferBadge {
                // Tabular digits plus the padded badge keep the item one width (hand test: it
                // jittered as the number changed).
                Label { Text(badge).monospacedDigit() } icon: { Image(systemName: "arrow.up.circle") }
                    .labelStyle(.titleAndIcon)
            } else {
                Image(systemName: "iphone.and.arrow.forward")
            }
        }
    }
}

/// Menu: native desk mode and panel-off mirror windows, clipboard sync, Quick Share receiver.
struct DeskMenu: View {
    @ObservedObject var desk: DeskController

    var body: some View {
        Text(desk.phoneLabel)
        if desk.phone != nil && desk.status != "Ready" {
            Text(desk.status).font(.caption)
        }

        Divider()

        if desk.showsLink {
            Button(desk.openWindows.contains(.phone) ? "Close Phone" : "Open Phone") { desk.toggle(.phone) }
                .disabled(!desk.canOpen(.phone))
        }
        Button(desk.openWindows.contains(.desk) ? "Close Desk Mode" : "Open Desk Mode") {
            desk.toggle(.desk)
        }
        .disabled(!desk.canOpen(.desk))
        Button(desk.openWindows.contains(.panelOff) ? "Close Phone Screen" : "Mirror Phone Screen (Panel Off)") {
            desk.toggle(.panelOff)
        }
        .disabled(desk.phone == nil)

        if let transfer = desk.transferLabel {
            Divider()
            Text(transfer)
            if desk.isSending {
                Button("Stop Sending") { desk.stopSending() }
            }
        }

        Divider()

        Button("Use Wi-Fi on This Network") { desk.approveNetwork() }
            .disabled(!desk.canApproveNetwork)
        if let setup = desk.wifiSetup {
            Text(setup).font(.caption)
        }

        if desk.showsLink {
            Divider()
            Text(desk.linkLabel)
            Button("Pair This Phone") { desk.pairPhone() }
                .disabled(!desk.canPair)
        }

        Divider()

        Toggle("Sync Clipboard", isOn: $desk.clipboardEnabled)
        Text(desk.quickShareLabel)
        Button("Show Received Files") {
            NSWorkspace.shared.open(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
        }

        Divider()

        // DeskController cleans up on every kind of quit.
        Button("Quit Mirror") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
