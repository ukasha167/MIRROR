import AppKit
import Testing
@testable import MirrorDesk

/// Springs, and the one card that is an app between its icon and the window. No window goes on screen.
@MainActor
@Suite("Motion", .timeLimit(.minutes(1)))
struct MotionTests {
    @Test("A spring ends at its target, whatever the steps are, and keeps its speed when it turns", arguments: [1.0, 0.8] as [CGFloat])
    func spring(_ damping: CGFloat) {
        var small = Spring(0, response: 0.4, damping: damping), large = small
        small.aim(100, velocity: 300)
        large.aim(100, velocity: 300)
        for _ in 0..<12 { small.step(1 / 120) }
        large.step(0.1)
        #expect(abs(small.value - large.value) < 0.001 && abs(small.velocity - large.velocity) < 0.01)
        let (value, velocity) = (small.value, small.velocity)
        small.aim(0)
        #expect(small.value == value && small.velocity == velocity)
        small.step(2)
        let ends = small.settle(within: 0.01)
        #expect(ends && small.value == 0 && small.velocity == 0)
    }

    @Test("Without a push a stiff spring does not swing over its target")
    func noOvershoot() {
        var spring = Spring(0, response: 0.35)
        spring.aim(1)
        for _ in 0..<200 {
            spring.step(1 / 60)
            #expect(spring.value <= 1.000_001)
        }
    }

    @Test("The speed of a hand counts its last moments, and a hand that rested has none")
    func handSpeed() {
        var speed = HandSpeed()
        for step in 0...10 { speed.moved(to: CGVector(dx: 0, dy: Double(step) * 10), at: Double(step) * 0.01) }
        #expect(abs(speed.at(0.1).dy - 1000) < 1)
        #expect(speed.at(0.3) == .zero)
        #expect(HandSpeed().at(1) == .zero)
    }

    @Test("An app opens and closes as fast as in the recordings of iPhone Mirroring")
    func speeds() {
        let icon = CardPlace(rect: CGRect(x: 30, y: 60, width: 58, height: 58), corner: 29)
        let window = CardPlace(rect: CGRect(x: 0, y: 0, width: 338, height: 732), corner: 40)
        func way(_ from: CardPlace, _ to: CardPlace, _ speed: CardMotion.Speed, after time: CGFloat) -> CGFloat {
            var motion = CardMotion(from)
            motion.aim(to, speed)
            motion.step(time)
            return (motion.width.value - from.rect.width) / (to.rect.width - from.rect.width)
        }
        #expect((0.42...0.62).contains(way(icon, window, .open, after: 0.065)))
        #expect((0.84...0.97).contains(way(icon, window, .open, after: 0.2)))
        #expect((0.4...0.65).contains(way(window, icon, .close, after: 0.1)))
        #expect(way(window, icon, .close, after: 0.4) > 0.98)
    }

    // MARK: - The stage

    private let size = CGSize(width: 338, height: 732)
    private let icon = IconPlace(rect: CGRect(x: 30, y: 60, width: 58, height: 58))
    private let look = AppLook(package: "com.example.mail", name: "Mail", iconCorner: 0.5)

    private func stage() -> (AppStageView, Told) {
        let stage = AppStageView(frame: CGRect(origin: .zero, size: size)), told = Told()
        stage.reducesMotion = { false }
        stage.clock.isManual = true
        stage.onOpened = { told.opened += 1 }
        stage.onClosed = { told.closed += 1 }
        stage.feed = { told.feeds.append($0 != nil) }
        return (stage, told)
    }

    private final class Told { var opened = 0, closed = 0, feeds: [Bool] = [] }

    @Test("The card starts as the round icon, fills the window, and waits there for the phone's picture")
    func opens() throws {
        let (stage, told) = stage()
        stage.open(look, from: icon)
        let card = try #require(stage.card)
        #expect(card.place == CardPlace(rect: icon.rect, corner: 29) && card.iconShare == 1)
        stage.clock.advance(3)
        #expect(stage.state == .opening && told.opened == 0 && card.place.rect == stage.bounds && card.iconShare == 0)
        stage.showLive()
        #expect(told.feeds == [true] && card.isLive)
        stage.clock.advance(1)
        #expect(told.opened == 1 && stage.state == .empty && stage.card == nil && told.feeds.last == false)
    }

    @Test("Home in the middle of opening turns the card around without a jump, and only the end tells")
    func turns() throws {
        let (stage, told) = stage()
        stage.open(look, from: icon)
        stage.clock.advance(0.1)
        let card = try #require(stage.card), before = card.place, share = card.iconShare
        stage.close(into: icon)
        #expect(card.place == before && card.iconShare == share && stage.card === card)
        stage.clock.advance(1 / 60)
        #expect(abs(card.place.rect.width - before.rect.width) < 60)
        #expect(stage.hitTest(CGPoint(x: 100, y: 100)) == nil, "Home can be used already")
        stage.clock.advance(3)
        #expect(told.closed == 1 && told.opened == 0 && stage.state == .empty)
    }

    @Test("A new app takes the place of one that still closes")
    func replaces() {
        let (stage, told) = stage()
        stage.open(look, from: icon)
        stage.clock.advance(0.2)
        stage.close(into: icon)
        stage.clock.advance(0.05)
        stage.open(AppLook(package: "com.example.maps"), from: icon)
        #expect(stage.card?.look.package == "com.example.maps" && stage.layer?.sublayers?.count == 1 && stage.state == .opening)
        stage.clock.advance(3)
        #expect(told.closed == 0)
    }

    @Test("An app without an icon on Home fades away. With Reduce Motion nothing moves")
    func others() throws {
        let (stage, told) = stage()
        stage.open(look, from: icon)
        stage.clock.advance(3)
        stage.close(into: nil)
        let card = try #require(stage.card)
        stage.clock.advance(3)
        #expect(told.closed == 1 && card.alpha < 0.01)
        stage.reducesMotion = { true }
        stage.open(look, from: icon)
        #expect(stage.card?.place.rect == stage.bounds)
    }

    @Test("A window that nobody sees goes to the end at once")
    func unseen() {
        let (stage, told) = stage()
        stage.clock.isManual = false
        stage.open(look, from: icon)
        stage.showLive()
        #expect(told.opened == 1 && stage.state == .empty)
    }
}
