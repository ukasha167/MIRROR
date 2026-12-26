import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink

@MainActor
@Suite("Dropped files over the link")
struct TransferTargetTests {
    private struct Broken: FileLink {
        let failure: LinkFailure
        func openFiles() async throws(LinkFailure) -> LinkConnection { throw failure }
    }

    private func events(_ item: URL, _ route: TransferTarget.Route) async -> [FileDropQueue.Event] {
        let target = TransferTarget()
        target.set(route)
        let queue = FileDropQueue { try await target.send($0, progress: $1) }
        var events: [FileDropQueue.Event] = []
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.onEvent = { event in
                events.append(event)
                if event == .idle { done.resume() }
            }
            queue.enqueue([item])
        }
        return events
    }

    @Test("Without the link a folder is refused with words, and at once")
    func folderNeedsLink() async throws {
        let folder = try TestFolder()
        let events = await events(folder.url, .init(serial: "SER1"))
        #expect(events.contains(.failed(
            fileName: folder.url.lastPathComponent, message: "Mirror can send a folder only to a paired phone. Pair it, or drop a zip file.")))
    }

    @Test("A failure of the link is final and says what to do")
    func linkFailure() async throws {
        let folder = try TestFolder()
        let file = try folder.write("a.txt", Data("a".utf8))
        let events = await events(file, .init(link: Broken(failure: .notPaired)))
        #expect(events.contains(.failed(
            fileName: "a.txt", message: "No phone is paired with this Mac. Connect the phone with a cable and pair it again.")))
    }

    @Test("The list of files that stayed is short")
    func missing() {
        let missing = (1...10).map { FileTransfer.Missing(path: "T/\($0)", reason: "No.") }
        let lines = DeskController.missingText(missing).split(separator: "\n")
        #expect(lines.count == 9 && lines.first == "T/1: No." && lines.last == "and 2 more")
    }
}
