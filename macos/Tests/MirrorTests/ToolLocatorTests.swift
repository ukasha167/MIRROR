import Foundation
import Testing
@testable import MirrorDesk

struct ToolLocatorTests {
    /// Makes an empty program at `path` below a new folder and returns that folder.
    private func folder(with path: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let tool = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: tool.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        return root
    }

    @Test("The app's own adb wins over one in PATH")
    func bundledFirst() throws {
        let app = try folder(with: "Contents/Helpers/adb")
        let bin = try folder(with: "adb")
        defer { [app, bin].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(try ToolLocator.find("adb", environment: ["PATH": bin.path], app: app) == "\(app.path)/Contents/Helpers/adb")
    }

    @Test("Without a bundle, adb comes from PATH")
    func pathNext() throws {
        let bin = try folder(with: "adb")
        defer { try? FileManager.default.removeItem(at: bin) }
        #expect(try ToolLocator.find("adb", environment: ["PATH": bin.path], app: bin) == "\(bin.path)/adb")
    }
}
