import Foundation

extension PhoneConnector {
    static let longestName = 40

    /// The user's own name for the phone, on this Mac only. Empty: the phone's.
    func rename(_ name: String) {
        guard facts.phone != nil else { return }
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.longestName))
        guard name != saved?.ownName ?? "" else { return }
        learn { $0.ownName = name.isEmpty ? nil : name }
        change { $0.phone = saved?.title ?? $0.phone }
    }
}
