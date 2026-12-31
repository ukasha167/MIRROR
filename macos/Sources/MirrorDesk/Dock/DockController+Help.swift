import AppKit

/// Longer texts, behind a button: what to do on the phone or in the network, and the details for a report.
extension DockController {
    func explain(_ help: ConnectScreen.Help) {
        switch help {
        case .charging:
            explain(words("Turn on USB debugging"), words("""
            1. On the phone, open Settings, About phone, and tap "Build number" seven times.
            2. Go back and open System, Developer options. On a Samsung phone they are at the end of Settings.
            3. Turn on USB debugging.
            4. Connect the cable and tap Allow on the phone.

            If the phone still only charges, use another cable. Some cables have no wires for data.
            """))
        case .networks:
            explain(words("Put both in the same network"), words("""
            Mirror reaches the phone when it is in the same Wi-Fi as this Mac. A guest network is another network, even from the same router.

            Without a common Wi-Fi, connect the cable, or turn on the phone's hotspot and join it with this Mac.
            """))
        case .blocked:
            explain(words("This Wi-Fi keeps devices apart"), words("""
            Cafes, hotels and offices often do not let two devices in their Wi-Fi reach each other. Nothing in Mirror can change that.

            Connect the cable, or turn on the phone's hotspot and join it with this Mac.
            """))
        }
    }

    func explain(_ title: String, _ text: String) {
        let alert = NSAlert()
        (alert.messageText, alert.informativeText) = (title, text)
        present(alert) { _ in }
    }

    func askToForget() {
        guard let name = connector.facts.phone else { return }
        let alert = NSAlert()
        alert.messageText = words("Forget \(name)?")
        alert.informativeText = words("This Mac deletes the pairing, the wallpaper and the window's place.") + " "
            + (connector.serial == nil ? words("Mirror's program stays on the phone, because the cable is not connected.") : words("Mirror's program goes from the phone too."))
        alert.addButton(withTitle: words("Forget")).hasDestructiveAction = true
        alert.addButton(withTitle: words("Cancel"))
        present(alert) { [weak self] in if $0 == .alertFirstButtonReturn { self?.forget() } }
    }

    private func present(_ alert: NSAlert, then done: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = window?.window, window.isVisible {
            alert.beginSheetModal(for: window, completionHandler: done)
        } else {
            done(alert.runModal())
        }
    }

    /// No serial, address or network name: people paste this into public reports.
    var details: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        let facts = connector.facts
        // What stands in brackets may hold a serial or an address.
        func kind(_ value: Any?) -> String { value.map { String(String(describing: $0).prefix { $0 != "(" }) } ?? "none" }
        return """
        Mirror \(version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        Screen: \(connector.screen?.title ?? "picture")
        Cable: \(facts.cable), reachable: \(facts.isReachable), network: \(facts.network), session: \(facts.session), failures: \(facts.failures)
        Set-up: \(kind(facts.setUp))\(facts.isByCode ? ", QR code" : "")
        Last failure: \(kind(facts.failure))
        Problem: \(facts.problem ?? "none")
        Newest error: \(Advice.lastKind ?? "none")
        """
    }

    func copyDetails() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(details, forType: .string)
    }
}
