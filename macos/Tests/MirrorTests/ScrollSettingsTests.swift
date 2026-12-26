import AppKit
import Foundation
import Testing
@testable import MirrorRenderer

@MainActor
struct ScrollSettingsTests {
    private let sent = LinkBox<[Data]>([])
    private let swipes = LinkBox<[BackSwipe]>([])
    private let view = MirrorSurfaceView(frame: CGRect(x: 0, y: 0, width: 100, height: 200))

    init() {
        view.videoSize = CGSize(width: 200, height: 400)
        view.onControl = { [sent] message in sent.edit { $0.append(message) } }
    }

    /// `field` 137 says whether the Mac scrolls the natural way. 99 is the phase: 1 began, 2 changed, 4 ended.
    private func event(_ dx: Double, _ dy: Double, phase: Int64, natural: Bool, x: CGFloat = 50) throws -> NSEvent {
        let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(try #require(CGEventField(rawValue: 137)), value: natural ? 1 : 0)
        // Without a window the place is the one on the screen, counted from the bottom.
        event.location = CGPoint(x: x, y: CGDisplayBounds(CGMainDisplayID()).height - 100)
        return try #require(NSEvent(cgEvent: event))
    }

    @Test("The content goes as on the Mac, or the way the user chose, at the chosen speed")
    func directions() {
        let hand = CGVector(dx: 2, dy: -8)
        func content(_ direction: ScrollSettings.Direction, _ speed: Double = 1, natural: Bool) -> CGVector {
            ScrollSettings(direction: direction, speed: speed).content(hand, isNatural: natural)
        }
        let against = CGVector(dx: -2, dy: 8)
        #expect(content(.mac, natural: true) == hand && content(.mac, natural: false) == against)
        #expect(content(.natural, natural: true) == hand && content(.natural, natural: false) == hand)
        #expect(content(.reversed, natural: true) == against && content(.reversed, natural: false) == against)
        #expect(content(.mac, 1.5, natural: true) == CGVector(dx: 3, dy: -12))
    }

    @Test("Nothing saved means the Mac's own way, and nonsense does no harm")
    func saved() throws {
        let name = "mirror-scroll-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(ScrollSettings.load(from: defaults) == ScrollSettings(direction: .mac, speed: 1))
        defaults.set("reversed", forKey: ScrollSettings.directionKey)
        defaults.set(1.5, forKey: ScrollSettings.speedKey)
        #expect(ScrollSettings.load(from: defaults) == ScrollSettings(direction: .reversed, speed: 1.5))
        defaults.set("sideways", forKey: ScrollSettings.directionKey)
        defaults.set(900.0, forKey: ScrollSettings.speedKey)
        #expect(ScrollSettings.load(from: defaults) == ScrollSettings(direction: .mac, speed: 2))
        #expect(ScrollSettings(speed: .nan).speed == 1)
    }

    @Test("The event says which way the fingers went", arguments: [true, false])
    func hand(natural: Bool) throws {
        let event = try event(0, -10, phase: 2, natural: natural)
        try #require(event.isDirectionInvertedFromDevice == natural && event.scrollingDeltaY == -10)
        let down: CGFloat = natural ? -10 : 10
        #expect(event.hand.dy == down)
    }

    @Test("The swipe back follows the fingers also on a Mac that scrolls the other way")
    func backSwipe() throws {
        view.takesBackSwipes = true
        view.onBackSwipe = { [swipes] swipe in swipes.edit { $0.append(swipe) } }
        for natural in [true, false] {
            swipes.edit { $0 = [] }
            // To the right, from the left edge.
            let step: Double = natural ? 40 : -40
            view.scrollWheel(with: try event(0, 0, phase: 1, natural: natural, x: 5))
            view.scrollWheel(with: try event(step, 0, phase: 2, natural: natural, x: 5))
            view.scrollWheel(with: try event(0, 0, phase: 4, natural: natural, x: 5))
            #expect(swipes.value.last == .ended(goesBack: true))
        }
        #expect(sent.value.isEmpty)
    }
}
