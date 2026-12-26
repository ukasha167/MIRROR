import Foundation

/// Connections for files. They belong to no session, and the state of the link does not depend on them.
extension PhoneLink: FileLink {
    struct OpenFiles {
        weak var connection: LinkConnection?
    }

    /// Searches for the phone when nothing reaches it. A cable that arrives later closes the connection, so that the
    /// transfer goes on over the cable.
    public func openFiles() async throws(LinkFailure) -> LinkConnection {
        guard let credentials else { throw .notPaired }
        guard !isAsleep else { throw .notConnected }
        let known = try await findPhone()
        // An older helper would take the channel for a broken Hello.
        guard known.welcome.minor >= LinkMessageType.openTransfer.since else {
            throw .notSupported(.openTransfer, phone: "\(known.welcome.major).\(known.welcome.minor)")
        }
        return try await openFiles(at: known.path, credentials)
    }

    /// Takes a path of `kind`, even when another is better. Only the checks on a real phone call this.
    package func openFiles(on kind: LinkPath.Kind) async throws(LinkFailure) -> LinkConnection {
        guard let phone, let credentials else { throw .notPaired }
        let chosen = finders.filter { $0.kind == kind }
        let found = try await LinkSearch.run(
            chosen, for: phone, credentials: credentials, clock: clock, limit: Self.searchLimit
        ).get()
        found.close()
        return try await openFiles(at: found.path, credentials)
    }

    private func openFiles(at path: LinkPath, _ credentials: LinkCredentials) async throws(LinkFailure) -> LinkConnection {
        let connection = try await LinkConnection.open(path, .files, credentials: credentials, clock: clock)
        files.removeAll { $0.connection == nil }
        files.append(OpenFiles(connection: connection))
        return connection
    }

    func moveFiles(to path: LinkPath) {
        guard path.kind == .usb else { return }
        for case let connection? in files.map(\.connection) where connection.path.kind != .usb { connection.close() }
    }

    /// Also breaks a transfer on purpose, for the checks on a real phone.
    package func closeFiles() {
        files.forEach { $0.connection?.close() }
        files = []
    }
}
