import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// The cards on their view, with hands on them. No window goes on screen.
@MainActor
@Suite("App Switcher: the view", .timeLimit(.minutes(1)))
struct SwitcherViewTests {
    private static let size = CGSize(width: 1100, height: 688)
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
        view.model.open()
        #expect(await mainEventually { view.cards.count == names.count && view.model.cards.allSatisfy { !$0.isWaiting } })
        return phone
    }

    private func key(_ code: UInt16) throws {
        view.keyDown(with: try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)))
    }

    private func center(_ index: Int) -> CGPoint {
        let frame = view.layout.frame(index, of: view.cards.count, scroll: view.scroll)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    @Test("Arrows select, Delete ends, Return opens, Escape closes, and nothing stays in memory")
    func keyboard() async throws {
        var phone = await opened(["Mail", "Maps", "Bank"])
        #expect(window.firstResponder === view && !view.isHidden && view.model.selected == 1)
        try key(124)
        try key(124)
        #expect(view.model.selected == 2)
        try key(123)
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

    @Test("A click opens, the button ends, and a click beside the cards closes")
    func clicks() async {
        var phone = await opened(["Mail", "Maps"])
        let frame = view.layout.frame(1, of: 2, scroll: 0)
        let button = view.cards[1].closeFrame
        view.click(at: CGPoint(x: frame.minX + button.midX, y: frame.minY + button.midY))
        #expect(phone.commands.map(\.task) == [11] && phone.commands.map(\.action) == [.end])
        view.click(at: center(0))
        #expect(phone.commands.last?.task == 10 && phone.commands.last?.action == .bringToFront && view.model.state == .closed)
        phone = await opened(["Mail"])
        view.click(at: CGPoint(x: 5, y: 5))
        #expect(phone.commands.isEmpty && view.model.state == .closed)
    }

    @Test("Up ends the app. A little up, down and sideways do not")
    func swipes() async {
        let phone = await opened(["Mail", "Maps"])
        func swipe(_ steps: [CGSize], every time: TimeInterval = 0.05) {
            view.begin(at: center(1), time: 1)
            for (index, step) in steps.enumerated() { view.move(by: step, time: 1 + time * Double(index + 1)) }
        }
        let rest = view.cards[1].layer.position
        swipe([CGSize(width: 0, height: 30)])
        #expect(view.cards[1].layer.position.y == rest.y + 30 && view.cards[0].layer.position.y == rest.y)
        view.finish(at: 9)
        #expect(view.cards[1].layer.position == rest)
        for steps in [[CGSize(width: 0, height: -300)], [CGSize(width: 200, height: 20), CGSize(width: 0, height: 300)]] {
            swipe(steps)
            view.finish(at: 9)
        }
        #expect(phone.commands.isEmpty && view.cards.count == 2)
        // Slow and far, then short and fast.
        swipe(Array(repeating: CGSize(width: 1, height: 20), count: 10))
        view.finish(at: 9)
        #expect(phone.commands.map(\.task) == [11])
        view.begin(at: center(0), time: 1)
        view.move(by: CGSize(width: 0, height: 25), time: 1.01)
        view.finish(at: 1.5)
        #expect(phone.commands.count == 1)
        view.begin(at: center(0), time: 2)
        view.move(by: CGSize(width: 0, height: 25), time: 2.01)
        view.finish(at: 2.02)
        #expect(phone.commands.map(\.task) == [11, 10] && view.model.state == .closed)
    }

    @Test("A long row scrolls to the selected card and no further")
    func scrolls() async throws {
        _ = await opened((1...8).map { "App \($0)" })
        for _ in 0..<10 { try key(124) }
        let last = view.layout.frame(7, of: 8, scroll: view.scroll)
        #expect(last.maxX <= Self.size.width && view.scroll == view.layout.scrollRange(8).upperBound)
        view.scroll(to: -50, animated: false)
        #expect(view.scroll == 0)
        #expect(SwitcherLayout(bounds: Self.size, count: 2).scrollRange(2) == 0...0)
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

    @Test("Motion: cards come in from the left, spring and grow. With Reduce Motion they only fade")
    func motion() async {
        for reduced in [true, false] {
            view.reducesMotion = { reduced }
            _ = await opened(["Mail", "Maps", "Bank"])
            #expect((view.cards[0].layer.animation(forKey: "open") == nil) == reduced)
            if !reduced {
                let open = view.cards[0].layer.animation(forKey: "open") as? CASpringAnimation
                #expect(open?.keyPath == "transform.translation.x" && open?.fromValue as? CGFloat == -view.bounds.width)
            }
            view.model.end(0)
            #expect((view.cards[0].layer.animation(forKey: "move") == nil) == reduced)
            let card = view.cards[1].layer
            view.model.choose(1)
            #expect((card.animation(forKey: "move") == nil) == reduced)
            #expect(await mainEventually { view.isHidden })
        }
    }

    @Test("Opened again while it fades out, it can be seen")
    func reopened() async throws {
        let phone = await opened(["Mail", "Maps"])
        view.model.close()
        #expect(!view.isHidden)
        view.model.open()
        phone.send(try #require(phone.asked.last))
        #expect((view.layer?.animation(forKey: "fade") as? CABasicAnimation)?.toValue as? Float == 1)
        // Longer than both fades: the end of the first must not hide the cards.
        try await Task.sleep(for: .milliseconds(500))
        #expect(!view.isHidden && view.cards.count == 2 && view.model.state == .open)
        #expect(view.layer?.animation(forKey: "fade") == nil && view.alphaValue == 1)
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
        // Inside the first picture, and beside all cards.
        let inside = try #require(bitmap.colorAt(x: Int(center(0).x) * 2, y: height - Int(center(0).y) * 2))
        let beside = try #require(bitmap.colorAt(x: 10, y: 10))
        #expect(inside != beside)
        if let folder = ProcessInfo.processInfo.environment["MIRROR_RENDER"] {
            try file.write(to: URL(fileURLWithPath: folder).appendingPathComponent("switcher-\(name == .aqua ? "light" : "dark").png"))
        }
    }
}
