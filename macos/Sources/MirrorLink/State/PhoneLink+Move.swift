extension PhoneLink {
    /// Moves every session to a path of `kind`, even from a cable to a network. The app never calls
    /// this, because the link chooses the best path itself. The checks on a real phone do.
    public func moveSessions(to kind: LinkPath.Kind) async throws(LinkFailure) {
        guard let phone, let credentials else { throw .notPaired }
        let chosen = finders.filter { $0.kind == kind }
        let found = try await LinkSearch.run(
            chosen, for: phone, credentials: credentials, clock: clock, limit: Self.searchLimit
        ).get()
        // It proved that the phone answers there. Each session opens its own connections.
        found.close()
        for session in openSessions { try await session.move(to: found.path) }
    }
}
