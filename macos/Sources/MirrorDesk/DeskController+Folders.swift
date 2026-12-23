import AppKit

/// Folders dropped on a mirror window. Sending them comes with milestone M4.
extension DeskController {
    static func splitFolders(_ urls: [URL]) -> (folders: [URL], files: [URL]) {
        let isFolder = { (url: URL) in
            (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? url.hasDirectoryPath
        }
        return (urls.filter(isFolder), urls.filter { !isFolder($0) })
    }

    static func explainFolders(_ folders: [URL]) {
        let alert = NSAlert()
        alert.messageText = folders.count == 1
            ? "\(short(folders[0].lastPathComponent)) is a folder, and Mirror cannot send folders yet"
            : "Mirror cannot send folders yet (\(folders.count) skipped)"
        alert.informativeText = "Compress it in Finder and drop the zip file instead."
        NSApp.activate()
        alert.runModal()
    }
}
