import Foundation

/// File names on the phone's shared storage.
enum PhoneFileName {
    /// Android refuses these in shared storage, along with control characters.
    private static let forbidden = Set<Unicode.Scalar>("\"*/:<>?\\|".unicodeScalars)
    /// Android allows 255 bytes. The rest is room for " (12)" when the name is taken.
    private static let maxBytes = 240

    /// `name` with each forbidden character replaced by an underscore, as Android's own
    /// downloads do, and cut to fit with its extension kept.
    static func clean(_ name: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in name.unicodeScalars {
            let bad = forbidden.contains(scalar) || scalar.value < 0x20 || scalar.value == 0x7F
            scalars.append(bad ? "_" : scalar)
        }
        let cleaned = String(scalars)
        guard cleaned.utf8.count > maxBytes else { return cleaned }
        var (base, ext) = split(cleaned)
        if ext.utf8.count > 32 { (base, ext) = (cleaned, "") }
        while base.utf8.count + ext.utf8.count > maxBytes { base.removeLast() }
        return base + ext
    }

    /// `("photo", ".jpg")`, or an empty extension.
    private static func split(_ name: String) -> (base: String, ext: String) {
        let ext = (name as NSString).pathExtension
        return ext.isEmpty ? (name, "") : ((name as NSString).deletingPathExtension, ".\(ext)")
    }

    /// Shell command that moves `source` to `name` in `dir` without replacing anything: when
    /// the name is taken it tries "name (1).ext", then "name (2).ext". Prints `saved=<path>`.
    static func moveCommand(from source: String, to name: String, in dir: String) -> String {
        let (base, ext) = split(name)
        let quote = AdbResumablePush.quote
        return "s=\(quote(source)); b=\(quote("\(dir)/\(base)")); e=\(quote(ext)); p=\"$b$e\"; n=1; "
            + "while [ -e \"$p\" ]; do p=\"$b ($n)$e\"; n=$((n+1)); done; "
            // -n covers a file that appears after the check.
            + "mv -n \"$s\" \"$p\" && [ ! -e \"$s\" ] && echo \"saved=$p\""
    }

    /// The path in a `saved=` line, or nil when the move failed.
    static func savedPath(in output: String) -> String? {
        output.split(whereSeparator: \.isNewline).last { $0.hasPrefix("saved=") }
            .map { String($0.dropFirst("saved=".count)) }
    }
}
