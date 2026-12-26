import Foundation
import MirrorLink

/// The end of a push over adb.
extension PhoneFileName {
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
