import Foundation

/// What the link learns about the paired phone and keeps.
extension PhoneLink {
    func remember(_ connection: LinkConnection) async {
        guard var phone else { return }
        if connection.path.kind != .usb, let host = connection.remoteHost { phone.remember(host) }
        if let port = connection.path.helperPort { phone.port = port }
        phone.model = connection.welcome.model
        phone.lastSeen = Date()
        self.phone = phone
        // Losing this costs one slower search. The link works without it.
        try? await store.save(phone)
    }

    func heard(_ message: PhoneScreen) async {
        guard let screen = ScreenSize(message), phone != nil, phone?.screen != screen else { return }
        phone?.screen = screen
        stateFeed.yield(state)
        try? await store.save(phone)
    }
}
