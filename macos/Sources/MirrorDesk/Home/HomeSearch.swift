import Foundation

/// Finds apps by name, ported from `AppSearch.kt`. Case and accents make no difference.
enum HomeSearch {
    /// Best first: prefix of the full name, prefix of any word, initials of words, then any substring.
    static func find(_ query: String, in apps: [HomeAppInfo]) -> [HomeAppInfo] {
        let wanted = simplify(query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return [] }
        return apps.sortedByName()
            .compactMap { app -> (Int, HomeAppInfo)? in
                guard let score = rank(wanted: wanted, name: simplify(app.label)) else { return nil }
                return (score, app)
            }
            .sorted { $0.0 < $1.0 }
            .map(\.1)
    }

    private static func rank(wanted: String, name: String) -> Int? {
        if name.hasPrefix(wanted) { return 0 }
        let words = wordsOf(name)
        if words.contains(where: { $0.hasPrefix(wanted) }) || name.contains(" \(wanted)") { return 1 }
        if words.count > 1 {
            let initials = String(words.compactMap(\.first))
            if initials.hasPrefix(wanted) { return 2 }
        }
        if name.contains(wanted) { return 3 }
        return nil
    }

    private static func wordsOf(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    private static func simplify(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
