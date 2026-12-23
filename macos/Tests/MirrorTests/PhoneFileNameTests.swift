import Foundation
import Testing
@testable import MirrorDesk

/// Stands in for the phone: sync writes a local file and shell commands run in /bin/sh, so
/// these tests check the files that end up on disk, not the text of the commands.
final class LocalPhoneStream: AdbByteStream {
    private var replies = Data()
    private var receiving: (path: String, body: Data)?

    func write(_ data: Data) throws {
        if receiving != nil || data.starts(with: Data("SEND".utf8)) { return try sync(data) }
        let service = String(decoding: data.dropFirst(4), as: UTF8.self)
        replies += Data("OKAY".utf8)
        guard service.hasPrefix("shell:") else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", String(service.dropFirst("shell:".count))]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = out
        try process.run()
        replies += out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
    }

    private func sync(_ data: Data) throws {
        let body = data.dropFirst(8)
        switch String(decoding: data.prefix(4), as: UTF8.self) {
        case "SEND":
            let spec = String(decoding: body, as: UTF8.self)
            receiving = (String(spec[..<spec.lastIndex(of: ",")!]), Data())
        case "DATA": receiving?.body += body
        default:
            try receiving?.body.write(to: URL(fileURLWithPath: receiving?.path ?? ""))
            receiving = nil
            replies += Data("OKAY\0\0\0\0".utf8)
        }
    }

    func read(_ count: Int) throws -> Data {
        let out = Data(replies.prefix(count))
        replies = Data(replies.dropFirst(count))
        return out
    }

    func close() {}
}

struct PhoneFileNameTests {
    /// A Mac folder to send from and a folder that plays /sdcard/Download.
    final class Folders {
        let mac: URL, phone: URL
        init() throws {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("push-\(UUID().uuidString)")
            mac = root.appendingPathComponent("mac")
            phone = root.appendingPathComponent("phone's Download")
            for dir in [mac, phone] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        }
        deinit { try? FileManager.default.removeItem(at: mac.deletingLastPathComponent()) }

        func send(_ name: String, _ text: String) throws -> String {
            let file = mac.appendingPathComponent(name)
            try Data(text.utf8).write(to: file)
            let push = AdbResumablePush(sync: AdbSyncPush(serial: "S", connect: { LocalPhoneStream() }))
            return try push.push(file, to: phone.path) { _, _ in true }
        }
        func onPhone() throws -> [String: String] {
            var files: [String: String] = [:]
            for name in try FileManager.default.contentsOfDirectory(atPath: phone.path) {
                files[name] = try String(contentsOf: phone.appendingPathComponent(name), encoding: .utf8)
            }
            return files
        }
    }

    @Test("Sending the same name again keeps the phone's first file (B5)")
    func neverOverwrites() throws {
        let folders = try Folders()
        _ = try folders.send("it's a note.txt", "one")
        _ = try folders.send("it's a note.txt", "two")
        let third = try folders.send("it's a note.txt", "three")
        #expect(third == folders.phone.path + "/it's a note (2).txt")
        #expect(try folders.onPhone() == ["it's a note.txt": "one", "it's a note (1).txt": "two",
                                          "it's a note (2).txt": "three"])
    }

    @Test("Names without an extension, and an empty file")
    func noExtension() throws {
        let folders = try Folders()
        _ = try folders.send("Makefile", "")
        _ = try folders.send("Makefile", "b")
        #expect(try folders.onPhone() == ["Makefile": "", "Makefile (1)": "b"])
    }

    @Test("Characters Android forbids become underscores (B6)")
    func forbidden() throws {
        let folders = try Folders()
        let remote = try folders.send("say \"hi\": what? <a|b>*\\.txt", "x")
        #expect(remote == folders.phone.path + "/say _hi__ what_ _a_b___.txt")
        #expect(try folders.onPhone().count == 1)
    }

    @Test("Long names are cut to fit Android's 255 bytes and keep the extension")
    func longName() {
        let name = PhoneFileName.clean(String(repeating: "\u{0627}", count: 200) + ".jpg")
        #expect(name.utf8.count <= 240)
        #expect(name.hasSuffix(".jpg"))
        let partial = AdbResumablePush.partialPath(for: URL(fileURLWithPath: "/" + String(repeating: "a", count: 255)))
        #expect((partial as NSString).lastPathComponent.utf8.count < 200)
    }

    @Test("Dropped folders are set aside so the user can be told (B6)") @MainActor
    func folders() throws {
        let folders = try Folders()
        let file = folders.mac.appendingPathComponent("a.txt")
        try Data().write(to: file)
        let split = DeskController.splitFolders([folders.phone, file])
        #expect(split.folders == [folders.phone])
        #expect(split.files == [file])
    }
}
