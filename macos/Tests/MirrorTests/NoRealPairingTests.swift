import Foundation
import Testing

/// A `DeskController` without arguments finds the Mac's real adb and the owner's real pairing. On 2027-01-02 two tests made one, so macOS asked for
/// the login password in the middle of a test run.
@Suite("Tests keep away from the owner's phone and keychain")
struct NoRealPairingTests {
    @Test func noTestUsesTheRealOnes() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        // In two parts, so that this file does not find itself.
        let real = ["DeskController" + "()", "KeychainPairing" + "Store("]
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        #expect(files.count > 50)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for name in real { #expect(!text.contains(name), "\(file.lastPathComponent) uses \(name)") }
        }
    }
}
