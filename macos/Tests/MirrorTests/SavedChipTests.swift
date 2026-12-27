import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// The banner after a file went to the phone.
@MainActor
@Suite("Banner after a file")
struct SavedChipTests {
    private func banner() -> (NSView, SavedChip) {
        let picture = NSView(frame: CGRect(x: 0, y: 0, width: 380, height: 800)), chip = SavedChip()
        chip.reducesMotion = { true }
        picture.addSubview(chip)
        NSLayoutConstraint.activate([
            chip.centerXAnchor.constraint(equalTo: picture.centerXAnchor), chip.bottomAnchor.constraint(equalTo: picture.bottomAnchor, constant: -28),
            chip.widthAnchor.constraint(lessThanOrEqualTo: picture.widthAnchor, constant: -24),
        ])
        return (picture, chip)
    }

    private func buttons(_ view: NSView) -> [NSButton] {
        view.isHidden ? [] : ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap(buttons)
    }

    private func click(_ chip: SavedChip, at point: CGPoint) throws {
        let event = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: chip.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                                                   windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        chip.mouseUp(with: event)
    }

    @Test("A click beside the buttons shows the folder, the buttons keep their work, and the cross only closes")
    func choices() throws {
        let (picture, chip) = banner()
        var chosen: [SavedChip.Choice] = []
        func show() { chip.show(file: "A photo with quite a long name.jpg", type: .jpeg, onChoice: { chosen.append($0) }) }
        show()
        #expect(chip.frame.width <= 356 && chip.frame.height >= 52)
        let all = buttons(chip)
        #expect(all.map(\.title) == ["Open", "Share", ""])
        let cross = chip.closeButton.convert(chip.closeButton.bounds, to: chip)
        #expect(chip.bounds.contains(cross) && all.dropLast().allSatisfy { $0.convert($0.bounds, to: chip).maxX <= cross.minX })
        #expect(picture.hitTest(CGPoint(x: chip.frame.minX + 60, y: chip.frame.midY)) === chip)
        #expect(picture.hitTest(chip.convert(CGPoint(x: cross.midX, y: cross.midY), to: picture)) === chip.closeButton)
        try click(chip, at: CGPoint(x: 60, y: 20))
        #expect(chosen == [.folder] && !chip.isShown)
        for button in all { show(); button.performClick(nil) }
        #expect(chosen == [.folder, .open, .share] && !chip.isShown)
    }

    @Test("A problem has only the cross, and a click on it does nothing")
    func problem() throws {
        let (_, chip) = banner()
        chip.show(problem: "Film.mp4 was not sent. The phone has too little free space. Delete something on the phone and drop it again.")
        #expect(buttons(chip) == [chip.closeButton] && chip.frame.width <= 356)
        try click(chip, at: CGPoint(x: 60, y: 20))
        #expect(chip.isShown)
        chip.closeButton.performClick(nil)
        #expect(!chip.isShown)
    }

    @Test("A folder has no Open and Share, but a click shows it")
    func folder() throws {
        let (_, chip) = banner()
        var chosen: [SavedChip.Choice] = []
        chip.show(file: "Trip", type: .folder, onChoice: { chosen.append($0) }, canOpen: false)
        #expect(buttons(chip) == [chip.closeButton])
        try click(chip, at: CGPoint(x: 60, y: 20))
        #expect(chosen == [.folder])
    }

    @Test("Without the phone the folder says so") func unreachable() async {
        await #expect(throws: LinkFailure.notConnected) { try await ShareCenter(transfers: TransferCenter()).showDownloads(on: 1) }
    }
}
