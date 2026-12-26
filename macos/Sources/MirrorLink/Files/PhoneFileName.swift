import Foundation

/// File names on the phone's shared storage.
public enum PhoneFileName {
    /// Android refuses these in shared storage, along with control characters. Each becomes the most similar
    /// one that it takes.
    private static let replacements: [Unicode.Scalar: Unicode.Scalar] = [
        "\"": "'", "*": "_", "/": "-", ":": "-", "<": "(", ">": ")", "?": "_", "\\": "-", "|": "-",
    ]
    /// Android allows 255 bytes. The rest is room for " (12)" when the name is taken.
    private static let maxBytes = 240

    /// `name` with other characters where Android refuses one, and cut to fit with its extension kept. Always in
    /// the composed form, because Android takes the two forms of "é" for two names.
    public static func clean(_ name: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in name.precomposedStringWithCanonicalMapping.unicodeScalars {
            let isControl = scalar.value < 0x20 || scalar.value == 0x7F
            scalars.append(isControl ? "_" : replacements[scalar] ?? scalar)
        }
        let cleaned = String(scalars)
        if ["", ".", ".."].contains(cleaned) { return "_" }
        return fit(cleaned, isFolder: false)
    }

    /// "photo (2).jpg". A folder keeps its dots: "v1.2 (2)".
    static func numbered(_ name: String, _ number: Int, isFolder: Bool) -> String {
        fit(name, " (\(number))", isFolder: isFolder)
    }

    /// `("photo", ".jpg")`, or an empty extension.
    package static func split(_ name: String) -> (base: String, ext: String) {
        let ext = (name as NSString).pathExtension
        return ext.isEmpty ? (name, "") : ((name as NSString).deletingPathExtension, ".\(ext)")
    }

    /// Puts `suffix` before the extension and shortens what is before it.
    private static func fit(_ name: String, _ suffix: String = "", isFolder: Bool) -> String {
        var (base, ext) = isFolder ? (name, "") : split(name)
        if ext.utf8.count > 32 { (base, ext) = (name, "") }
        while base.utf8.count + suffix.utf8.count + ext.utf8.count > maxBytes { base.removeLast() }
        return base + suffix + ext
    }
}
