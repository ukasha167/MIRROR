import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The cards on their view, with hands on them. No window goes on screen.
@MainActor
@Suite("App Switcher: the view", .timeLimit(.minutes(1)))
struct SwitcherViewTests {
    private nonisolated static let size = CGSize(width: 1100, height: 688), phoneSize = CGSize(width: 338, height: 732)
    private let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    private let view = SwitcherView(frame: CGRect(origin: .zero, size: size))

    init() {
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.reducesMotion = { true }
    }

    private func opened(_ names: [String], blocked: Set<UInt32> = []) async -> SwitcherFakePhone {
        let phone = SwitcherFakePhone(view.model, names)
        phone.blocked = blocked
        view.present()
        #expect(await mainEventually { view.cards.count == names.count && view.model.cards.allSatisfy { !$0.isWaiting } })
        return phone
    }

    private func key(_ code: UInt16) throws {
        view.keyDown(with: try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)))
    }

    private func center(_ index: Int) -> CGPoint { CGPoint(x: view.rect(index).midX, y: view.rect(index).midY) }

    @Test("Arrows select, Delete ends, Return opens, Escape closes, and nothing stays in memory")
    func keyboard() async throws {
        var phone = await opened(["Mail", "Maps", "Bank"])
        #expect(window.firstResponder === view && !view.isHidden && view.model.selected == 1)
        // The first key only shows what is selected. Older apps are on the left.
        try key(123)
        #expect(view.model.selected == 1 && view.cards.map(\.isSelected) == [false, true, false] && view.front.value == 1)
        try key(123)
        try key(123)
        #expect(view.model.selected == 2 && view.front.value == 2)
        try key(124)
        try key(51)
        #expect(phone.commands.map(\.task) == [11] && view.cards.count == 2 && view.model.selected == 1)
        try key(36)
        #expect(phone.commands.last?.task == 12 && phone.commands.last?.action == .bringToFront)
        #expect(await mainEventually { view.isHidden && view.cards.isEmpty })
        phone = await opened(["Mail"])
        try key(0)
        #expect(!view.isHidden && view.model.state == .open)
        try key(53)
        #expect(view.model.state == .closed && phone.commands.isEmpty)
        #expect(await mainEventually { view.isHidden && view.cards.isEmpty })
    }

    @Test("A click opens, also on the part of an older card that shows, and a click beside the cards goes Home", arguments: [size, phoneSize])
    func clicks(_ size: CGSize) async {
        window.setContentSize(size)
        var phone = await opened(["Mail", "Maps"])
        #expect(view.layout.isDeck == (size == Self.phoneSize))
        view.click(at: center(0))
        #expect(phone.commands.map(\.task) == [10] && phone.commands.last?.action == .bringToFront && view.model.state == .closed)
        phone = await opened(["Mail", "Maps"])
        view.click(at: CGPoint(x: max(2, view.rect(1).minX + 4), y: view.rect(1).midY))
        #expect(phone.commands.map(\.task) == [11] && view.model.state == .closed)
        phone = await opened(["Mail"])
        var homes = 0
        view.onHome = { homes += 1 }
        view.click(at: CGPoint(x: 5, y: 5))
        #expect(phone.commands.isEmpty && homes == 1)
    }

    @Test("Up ends the app. A little up, down and sideways do not")
    func swipes() async {
        let phone = await opened(["Mail", "Maps"])
        func swipe(_ index: Int, _ steps: [CGVector], every time: TimeInterval = 0.05) -> TimeInterval {
            view.begin(at: center(index), time: 1)
            for (step, move) in steps.enumerated() { view.move(by: move, time: 1 + time * Double(step + 1)) }
            return 1 + time * Double(steps.count)
        }
        let rest = view.rect(1)
        _ = swipe(1, [CGVector(dx: 0, dy: 30)])
        #expect(view.rect(1).minY == rest.minY + 30 && view.rect(0).minY == rest.minY)
        view.finish(at: 9)
        #expect(abs(view.rect(1).minY - rest.minY) < 1)
        // Down, and first sideways.
        for steps in [[CGVector(dx: 0, dy: -300)], [CGVector(dx: 20, dy: 2), CGVector(dx: 0, dy: 300)]] {
            _ = swipe(1, steps)
            view.finish(at: 9)
        }
        #expect(phone.commands.isEmpty && view.cards.count == 2)
        // Slow and far, then short and fast.
        _ = swipe(1, Array(repeating: CGVector(dx: 1, dy: 20), count: 10))
        view.finish(at: 9)
        #expect(phone.commands.map(\.task) == [11])
        _ = swipe(0, [CGVector(dx: 0, dy: 25)], every: 0.02)
        view.finish(at: 9)
        #expect(phone.commands.count == 1)
        let end = swipe(0, Array(repeating: CGVector(dx: 0, dy: 20), count: 3), every: 0.016)
        view.finish(at: end)
        #expect(phone.commands.map(\.task) == [11, 10] && view.model.state == .closed)
    }

    @Test("The card in front stays under the fingers, and the row rolls on from their speed to a whole card", arguments: [size, phoneSize])
    func scrolls(_ size: CGSize) async {
        window.setContentSize(size)
        _ = await opened((1...8).map { "App \($0)" })
        view.clock.isManual = true
        let start = center(0), step = view.layout.step
        view.begin(at: start, time: 1)
        for index in 1...5 { view.move(by: CGVector(dx: step / 10, dy: 0), time: 1 + Double(index) * 0.016) }
        #expect(abs(view.front.value - 0.5) < 0.001)
        let speed = view.gesture?.speed.at(1.08).dx ?? 0
        view.finish(at: 1.08)
        #expect(speed > 0 && view.front.value > 0.499 && abs(view.front.velocity - speed / step) < 0.01)
        view.clock.advance(3)
        #expect(view.front.target >= 1 && view.front.target == view.front.target.rounded() && abs(view.front.value - view.front.target) < 0.01)
        // Not beyond the ends.
        view.begin(at: start, time: 5)
        view.move(by: CGVector(dx: -step * 20, dy: 0), time: 5.1)
        view.finish(at: 9)
        view.clock.advance(3)
        #expect(view.front.target == 0 && abs(view.front.value) < 0.01)
    }

    @Test("The newest card lies on top, also when the phone sends its list again")
    func order() async throws {
        _ = await opened(["Mail", "Maps", "Bank"])
        func isNewestOnTop() -> Bool {
            let all = view.layer?.sublayers ?? []
            let places = view.cards.compactMap { card in all.firstIndex { $0 === card.layer } }
            return places.count == view.cards.count && places == places.sorted(by: >)
        }
        #expect(isNewestOnTop())
        view.model.close()
        _ = await opened(["Notes", "Mail", "Maps", "Bank"])
        #expect(isNewestOnTop())
    }

    @Test("A row that is caught stops under the hand")
    func caught() async {
        _ = await opened((1...8).map { "App \($0)" })
        view.clock.isManual = true
        view.front.aim(5)
        view.clock.run()
        view.clock.advance(0.1)
        let value = view.front.value
        #expect(value > 0.1 && value < 4.9)
        view.begin(at: center(1), time: 1)
        view.clock.advance(1)
        #expect(view.front.value == value)
    }

    @Test("The places: the front card is where the recording has it, and no place jumps")
    func places() {
        let deck = SwitcherLayout(bounds: Self.phoneSize)
        #expect(abs(deck.rect(0).minX / Self.phoneSize.width - 0.18) < 0.001 && abs(deck.rect(0).width / Self.phoneSize.width - 0.67) < 0.001)
        var last = deck.rect(-1.5)
        for step in stride(from: -1.49, through: 6, by: 0.01) {
            let rect = deck.rect(step)
            #expect(rect.minX < last.minX && last.minX - rect.minX < Self.phoneSize.width * 0.02)
            last = rect
        }
        #expect(!deck.isSeen(6) && !deck.isSeen(-1.6) && deck.isSeen(1))
    }

    @Test("VoiceOver finds each card by name, opens it and ends it")
    func voiceOver() async throws {
        let phone = await opened(["Mail", "Maps"])
        let cards = try #require(view.accessibilityChildren() as? [SwitcherCardElement])
        #expect(cards.map { $0.accessibilityLabel() } == ["Mail", "Maps"] && cards.allSatisfy { $0.accessibilityRole() == .button })
        #expect(cards.map { $0.isAccessibilitySelected() } == [false, true])
        #expect(cards[0].accessibilityCustomActions()?.map(\.name) == ["End app"])
        #expect(cards[0].accessibilityCustomActions()?.first?.handler?() == true)
        #expect(cards[1].accessibilityPerformPress())
        #expect(phone.commands.map(\.task) == [10, 11] && phone.commands.map(\.action) == [.end, .bringToFront])
    }

    @Test("Motion: the cards come in from the left. With Reduce Motion they are in their places at once")
    func motion() async {
        view.clock.isManual = true
        for reduced in [true, false] {
            view.reducesMotion = { reduced }
            _ = await opened(["Mail", "Maps", "Bank"])
            #expect((view.rect(0).minX < 0) == !reduced)
            view.clock.advance(2)
            #expect(abs(view.rect(0).minX - view.layout.rect(0).minX) < 2)
            view.model.close()
            view.clock.advance(2)
            #expect(view.isHidden && view.cards.isEmpty)
        }
    }

    @Test("Opened again while it goes away, it can be seen")
    func reopened() async throws {
        view.clock.isManual = true
        let phone = await opened(["Mail", "Maps"])
        view.clock.advance(2)
        view.model.close()
        view.clock.advance(0.05)
        #expect(!view.isHidden)
        view.present()
        phone.send(try #require(phone.asked.last))
        view.clock.advance(2)
        #expect(!view.isHidden && view.cards.count == 2 && view.model.state == .open)
        #expect(abs(view.rect(0).minX - view.layout.rect(0).minX) < 2)
    }

    @Test("The window's app is not a new picture: its card moves from the hand into the row and back into the window")
    func adopts() async throws {
        view.clock.isManual = true
        let place = CardPlace(rect: CGRect(x: 60, y: 200, width: 200, height: 430), corner: 20)
        let card = AppCard(AppLook(package: "com.example.mail", name: "Mail"), full: Self.size, zoom: 1, at: place)
        view.takeCard = { card }
        view.hold(at: place)
        _ = await opened(["Mail", "Maps"])
        #expect(view.cards[0].card === card && view.rect(0) == place.rect)
        // The hand goes on, and the card stays under it.
        var moved = place
        moved.rect.origin.x += 40
        view.hold(at: moved)
        view.clock.advance(1)
        #expect(view.rect(0) == moved.rect)
        view.letGo()
        view.clock.advance(0.05)
        #expect(view.rect(0) != moved.rect && view.rect(0) != view.layout.rect(0))
        view.clock.advance(2)
        #expect(abs(view.rect(0).midX - view.layout.rect(0).midX) < 1)
        var given: (AppCard, Bool)?
        view.openCard = { given = ($0, $1); return true }
        view.close(.back)
        #expect(given?.0 === card && given?.1 == false)
    }

    /// Set `MIRROR_RENDER` to a folder to look at the pictures.
    @Test("Looks right in light and dark", arguments: [NSAppearance.Name.aqua, .darkAqua])
    func renders(_ name: NSAppearance.Name) async throws {
        window.appearance = NSAppearance(named: name)
        _ = await opened(["Mail", "Maps with a name that is far too long for its card to show", "Bank"], blocked: [12])
        let (width, height) = (Int(Self.size.width) * 2, Int(Self.size.height) * 2)
        let file = SwitcherSamples.file(.png, width: width, height: height) { context in
            context.scaleBy(x: 2, y: 2)
            // The blur behind the cards exists only on screen.
            context.setFillColor(gray: name == .aqua ? 0.86 : 0.17, alpha: 1)
            context.fill(CGRect(origin: .zero, size: Self.size))
            for card in view.cards {
                context.saveGState()
                context.translateBy(x: card.layer.frame.minX, y: card.layer.frame.minY)
                card.layer.render(in: context)
                context.restoreGState()
            }
        }
        let bitmap = try #require(NSBitmapImageRep(data: file))
        #expect(view.cards.map(\.card.hasPicture) == [true, true, false])
        // Inside the first picture, and beside all cards.
        let inside = try #require(bitmap.colorAt(x: Int(center(0).x) * 2, y: height - Int(center(0).y) * 2))
        let beside = try #require(bitmap.colorAt(x: 10, y: 10))
        #expect(inside != beside)
        if let folder = ProcessInfo.processInfo.environment["MIRROR_RENDER"] {
            try file.write(to: URL(fileURLWithPath: folder).appendingPathComponent("switcher-\(name == .aqua ? "light" : "dark").png"))
        }
    }
}
