import Foundation

/// A text for the user, in the language of the Mac. The English text is the key in `Resources/Localizable.xcstrings`.
/// `WordsTests` fails when a key is missing there.
public func words(_ key: String.LocalizationValue) -> String { Words.find(key) }

public enum Words {
    /// Tests and the gallery of screens set it. Nil: the user's own language.
    @TaskLocal public static var language: String?

    /// The best one for this Mac's list of languages. Foundation would ask the program's own bundle, and the command
    /// line tools have none.
    private static let ofThisMac = Bundle.preferredLocalizations(from: Bundle.module.localizations, forPreferences: Locale.preferredLanguages).first ?? "en"
    private static let bundles: [String: Bundle] = Dictionary(uniqueKeysWithValues: Bundle.module.localizations.compactMap { name in
        Bundle.module.path(forResource: name, ofType: "lproj").flatMap(Bundle.init(path:)).map { (name, $0) }
    })

    static func find(_ key: String.LocalizationValue) -> String {
        let name = language ?? ofThisMac
        guard let bundle = bundles[name] else { return String(localized: key, bundle: .module) }
        let text = String(localized: key, bundle: bundle, locale: language.map(Locale.init(identifier:)) ?? .current)
        return Locale.Language(identifier: name).characterDirection == .rightToLeft ? fromTheRight(text) : text
    }

    /// The first letter decides on which side a sentence starts. An Urdu one that begins with "macOS" would start at the
    /// left, so it gets an invisible right-to-left mark in front.
    static func fromTheRight(_ text: String) -> String {
        guard let first = text.unicodeScalars.first, first.isASCII, first.properties.isAlphabetic,
              text.unicodeScalars.contains(where: { ("\u{0600}"..."\u{06FF}").contains($0) }) else { return text }
        return "\u{200F}" + text
    }
}
