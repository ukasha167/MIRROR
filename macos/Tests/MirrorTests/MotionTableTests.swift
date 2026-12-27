import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The last rows of the motion table: files over the window, the ring where they were dropped, the chip after a copy, and
/// the panel for a slow paste. No window goes on screen.
@MainActor
@Suite("Drop, copy and paste on screen", .timeLimit(.minutes(1)))
struct MotionTableTests {
    private let center = ShareCenter(transfers: TransferCenter())
    private let file = URL(fileURLWithPath: "/tmp/a.pdf"), other = URL(fileURLWithPath: "/tmp/b.pdf")

    private func eventually(_ isTrue: () -> Bool) async -> Bool {
        for _ in 0..<400 {
            if isTrue() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return isTrue()
    }

    private func lift(_ size: CGSize, reduced: Bool = false) -> (PictureLift, NSView) {
        let view = NSView(frame: CGRect(origin: .zero, size: size))
        view.wantsLayer = true
        let lift = PictureLift(view) { reduced }
        lift.room = { CGSize(width: 6, height: 6) }
        return (lift, view)
    }

    @Test("The phone comes up by 1.5%, and by less where the window has no room")
    func size() {
        #expect(lift(CGSize(width: 340, height: 740)).0.most == 1.015)
        #expect(lift(CGSize(width: 1200, height: 740)).0.most == 1.01)
        let (none, _) = lift(CGSize(width: 340, height: 740))
        none.room = { .zero }
        #expect(none.most == 1)
    }

    @Test("One tick for each visit, not for the way from the picture to the edge. The layer keeps its place")
    func ticks() {
        let (lift, view) = lift(CGSize(width: 340, height: 740))
        var time = 0.0, ticks = 0, changes: [Bool] = []
        (lift.now, lift.tick, lift.onChange) = ({ time }, { ticks += 1 }, { changes.append($0) })
        lift.set(.frame, true)
        lift.set(.frame, false)
        lift.set(.picture, true)
        #expect(ticks == 1 && lift.isUp && view.layer?.animation(forKey: "lift") != nil)
        #expect(view.layer.map { CATransform3DIsIdentity($0.transform) } == true)
        lift.set(.picture, false)
        time = 1
        lift.set(.picture, true)
        #expect(ticks == 2 && changes == [true, false, true, false, true])
    }

    @Test("Reduce Motion: a tick and a shadow, no movement")
    func reduced() {
        let (lift, view) = lift(CGSize(width: 340, height: 740), reduced: true)
        var ticks = 0
        lift.tick = { ticks += 1 }
        lift.set(.picture, true)
        #expect(ticks == 1 && lift.isUp && view.layer?.animation(forKey: "lift") == nil)
    }

    private func ring(_ files: [URL], at point: CGPoint = CGPoint(x: 100, y: 100)) -> (DropRing, NSView) {
        let parent = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 600)), ring = DropRing(files, center.transfers, moves: true)
        ring.show(in: parent, at: point)
        return (ring, parent)
    }

    @Test("The ring shows the numbers of the toolbar and ends when the last file is there")
    func arrives() async {
        let (ring, parent) = ring([file, other])
        let jobs = [file, other].map { TransferCenter.Job(name: $0.lastPathComponent, toPhone: true, done: 40, total: 100, place: $0) }
        center.transfers.update(jobs)
        #expect(ring.percent == 40 && ring.percent == center.transfers.whole?.percent)
        center.transfers.end(jobs[0].id, isThere: true)
        #expect(!ring.isOver)
        center.transfers.end(jobs[1].id, isThere: true)
        #expect(ring.arrived == true)
        #expect(await eventually { parent.subviews.isEmpty })
    }

    @Test("A file that was stopped or failed gets no tick")
    func fails() {
        let (ring, _) = ring([file, other])
        let jobs = [file, other].map { TransferCenter.Job(name: "a", toPhone: true, total: 100, place: $0) }
        center.transfers.update(jobs)
        center.transfers.end(jobs[0].id)
        center.transfers.end(jobs[1].id, isThere: true)
        #expect(ring.arrived == false)
    }

    @Test("A file too quick for the list counts too")
    func quick() {
        let (ring, _) = ring([file])
        center.transfers.end(UUID(), isThere: true, place: other)
        #expect(!ring.isOver)
        center.transfers.end(UUID(), isThere: true, place: file)
        #expect(ring.arrived == true)
    }

    @Test("Near an edge all of the ring stays in the picture")
    func edge() {
        for point in [CGPoint(x: 0, y: 0), CGPoint(x: 300, y: 600), CGPoint(x: -50, y: 900)] {
            let (ring, parent) = ring([file], at: point)
            #expect(parent.bounds.contains(ring.frame))
        }
    }

    @Test("The chip after a copy brings the toolbar, names only the kind, and goes by itself")
    func chip() async {
        let toolbar = ToolbarView(buttons: [.home, .recents, .shelf])
        toolbar.frame = CGRect(x: 0, y: 0, width: 352, height: 700)
        toolbar.isSheet = true
        toolbar.layoutSubtreeIfNeeded()
        var isOver = false
        toolbar.showCopy(.files(3)) { isOver = true }
        #expect(toolbar.copy.isShown && toolbar.copy.text == "3 files copied")
        toolbar.showCopy(.text) { isOver = true }
        toolbar.layoutSubtreeIfNeeded()
        let chip = toolbar.copy.convert(toolbar.copy.bounds, to: toolbar)
        let buttons = toolbar.controls.map { $0.convert($0.bounds, to: toolbar) }
        #expect(chip.width > 60 && buttons.allSatisfy { !$0.intersects(chip) })
        #expect(await eventually { isOver } && !toolbar.copy.isShown)
    }

    @Test("Both sides of the clipboard tell what kind it was")
    func kinds() {
        let board = NSPasteboard(name: .init("mirror-kinds-\(UUID().uuidString)"))
        let clipboard = ShareClipboard(center, pasteboard: board)
        var kinds: [CopyChip.Kind] = []
        clipboard.onCopied = { kinds.append($0) }
        clipboard.start()
        func file(_ name: String, _ mime: String) -> PhoneFile { PhoneFile(id: UUID(), name: name, mime: mime, size: 1) }
        clipboard.received(.init(text: "hello there"))
        clipboard.received(.init(text: "https://example.com/a"))
        clipboard.received(.init(files: [file("a.jpg", "image/jpeg")]))
        clipboard.received(.init(files: [file("a.pdf", "application/pdf")]))
        clipboard.received(.init(files: [file("a.pdf", "application/pdf"), file("b.pdf", "application/pdf")]))
        clipboard.stop()
        #expect(kinds == [.text, .link, .picture, .file, .files(2)])
    }

    @Test("The paste panel names the phone and has a Cancel that ends the wait")
    func paste() throws {
        let wait = FetchWait()
        let task = Task<Void, Never> { try? await Task.sleep(for: .seconds(60)) }
        wait.follow(task)
        let owner = PastePanel("film.mp4", from: "Pixel 7 Pro") { wait.cancel() }, panel = owner.make()
        // The button keeps its target only weakly.
        defer { withExtendedLifetime(owner) {} }
        #expect(panel.title == "Pasting from Pixel 7 Pro" && panel.styleMask.contains(.nonactivatingPanel))
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let content = try #require(panel.contentView)
        let cancel = try #require(all(content).compactMap { $0 as? NSButton }.first { $0.title == "Cancel" })
        cancel.performClick(nil)
        #expect(wait.isDone && wait.place == nil && task.isCancelled)
        // The last bytes came at the same moment.
        wait.end(file)
        #expect(wait.place == nil)
    }

    @Test("The window grows from the Dock's side, or from the menu bar")
    func origin() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        func anchor(_ usable: CGRect, _ origin: MirrorWindowController.Origin = .dock) -> CGPoint { origin.anchor(of: screen, usable: usable) }
        #expect(anchor(CGRect(x: 0, y: 70, width: 1440, height: 800)) == CGPoint(x: 0.5, y: 0))
        #expect(anchor(CGRect(x: 70, y: 0, width: 1370, height: 870)) == CGPoint(x: 0, y: 0.5))
        #expect(anchor(CGRect(x: 0, y: 0, width: 1370, height: 870)) == CGPoint(x: 1, y: 0.5))
        #expect(anchor(CGRect(x: 0, y: 70, width: 1440, height: 800), .menuBar) == CGPoint(x: 0.5, y: 1))
    }
}
