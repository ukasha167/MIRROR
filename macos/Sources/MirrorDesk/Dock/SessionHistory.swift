import Foundation

/// One time that the phone was used from this Mac. It names no app and no network.
struct SavedSession: Codable, Equatable, Sendable {
    let start: Date
    /// Nil while it runs, and when Mirror stopped before it could write the end.
    var end: Date?
}

/// The newest sessions, the newest first. They lie next to the phone's looks, so "Forget This Phone" deletes them too.
struct SessionHistory: Equatable, Sendable {
    static let limit = 100

    private(set) var sessions: [SavedSession] = []
    /// The first of `sessions` still runs.
    private(set) var isRunning = false
    private let file: URL

    /// Empty when none is saved, or when the file cannot be read.
    init(folder: URL) {
        file = folder.appendingPathComponent("sessions.json")
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([SavedSession].self, from: data) {
            sessions = Array(saved.prefix(Self.limit))
        }
    }

    /// The first picture came. A session that is silent for a while and comes back is still the same one.
    mutating func begin(at time: Date) {
        guard !isRunning else { return }
        isRunning = true
        sessions = Array(([SavedSession(start: time)] + sessions).prefix(Self.limit))
        save()
    }

    mutating func end(at time: Date) {
        guard isRunning else { return }
        isRunning = false
        // The Mac's clock may have been set back meanwhile.
        sessions[0].end = max(time, sessions[0].start)
        save()
    }

    /// Keeps the one that runs.
    mutating func clear() {
        sessions = isRunning ? Array(sessions.prefix(1)) : []
        save()
    }

    /// For a phone that is forgotten. The end of its session comes later, and must not write the file again.
    mutating func forget() {
        (sessions, isRunning) = ([], false)
        try? FileManager.default.removeItem(at: file)
    }

    /// Nothing depends on the history, so a disk that is full only costs the entry.
    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? JSONEncoder().encode(sessions).write(to: file, options: .atomic)
    }
}

extension PhoneConnector {
    /// The window's session changed to this.
    func note(_ session: ConnectFacts.Session) {
        switch session {
        case .live: history.begin(at: today())
        case .none, .starting: history.end(at: today())
        // The first picture has not come, or the phone is silent and may come back.
        case .opened, .broken: break
        }
    }

    func clearHistory() {
        history.clear()
        onFacts()
    }
}
