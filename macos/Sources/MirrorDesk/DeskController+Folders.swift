import AppKit
import MirrorLink

/// Folders dropped on a mirror window.
extension DeskController {
    /// The rest of the folder is on the phone.
    static func explainMissing(_ missing: [FileTransfer.Missing], of item: URL) {
        let alert = NSAlert()
        let name = short(item.lastPathComponent)
        alert.messageText = missing.count == 1
            ? "One file in \(name) was not sent" : "\(missing.count) files in \(name) were not sent"
        alert.informativeText = missingText(missing)
        NSApp.activate()
        alert.runModal()
    }

    static func missingText(_ missing: [FileTransfer.Missing]) -> String {
        let shown = missing.prefix(8).map { "\(short($0.path, limit: 60)): \($0.reason)" }
        let rest = missing.count - shown.count
        return (shown + (rest > 0 ? ["and \(rest) more"] : [])).joined(separator: "\n")
    }
}
