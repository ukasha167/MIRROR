import Foundation

/// A text for the user, in the language of the Mac. The English text is the key in `Resources/Localizable.xcstrings`.
/// `WordsTests` fails when a key is missing there.
public func words(_ key: String.LocalizationValue) -> String { Words.find(key) }

public enum Words {
    /// Tests and the gallery of screens set it. Nil: the user's own language.
    @TaskLocal public static var language: String?

    static func find(_ key: String.LocalizationValue) -> String {
        guard let language, let path = Bundle.module.path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path) else {
            return String(localized: key, bundle: .module)
        }
        return String(localized: key, bundle: bundle, locale: Locale(identifier: language))
    }
}
