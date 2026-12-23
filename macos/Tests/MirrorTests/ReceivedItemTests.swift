import Foundation
import Testing
@testable import NearbyShare

/// Everything here comes from the other device on the Wi-Fi, so none of it can be trusted.
struct ReceivedItemTests {
    @Test("A received name cannot leave the Downloads folder (B7)", arguments: [
        ("../x.plist", "x.plist"),
        ("../../Library/LaunchAgents/x.plist", "x.plist"),
        ("/etc/hosts", "hosts"),
        ("photo.jpg", "photo.jpg"),
        ("Résumé (1).pdf", "Résumé (1).pdf"),
    ])
    func staysInFolder(sent: String, saved: String) {
        #expect(ReceivedItem.fileName(sent) == saved)
    }

    @Test("Hidden, empty and unprintable names are refused (B7)",
          arguments: ["", ".", "..", "a/..", ".zshrc", "x/.ssh", "folder/", "a\0b.txt", "a\nb.txt"])
    func refused(sent: String) {
        #expect(ReceivedItem.fileName(sent) == nil)
    }

    @Test("Two files with one name in one transfer get two destinations")
    func sameNameTwice() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("old".utf8).write(to: folder.appendingPathComponent("a.txt"))

        let first = ReceivedItem.destination(for: "a.txt", in: folder, taken: [])
        #expect(first.lastPathComponent == "a (1).txt")
        // The Mac's disk ignores case, so "A (1).txt" is the same file.
        let second = ReceivedItem.destination(for: "A.txt", in: folder, taken: [first.path.lowercased()])
        #expect(second.lastPathComponent == "A (2).txt")
    }

    @Test("Only http and https links are kept (B8)", arguments: [
        ("https://example.com/a?b=c", true),
        ("HTTP://example.com", true),
        (" https://example.com\n", true),
        ("file:///etc/passwd", false),
        ("ssh://example.com", false),
        ("x-apple.systempreferences:com.apple.preference.security", false),
        ("javascript:alert(1)", false),
        ("https:///no-host", false),
        ("example.com", false),
    ])
    func links(sent: String, kept: Bool) {
        #expect((ReceivedItem.link(from: Data(sent.utf8), accepted: true) != nil) == kept)
    }

    @Test("A link that arrives before the user accepts is dropped")
    func linkBeforeAccept() {
        #expect(ReceivedItem.link(from: Data("https://example.com".utf8), accepted: false) == nil)
    }
}
