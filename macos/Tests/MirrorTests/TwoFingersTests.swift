import CoreGraphics
import Testing
@testable import MirrorRenderer

struct TwoFingersTests {
    private static let screen = CGSize(width: 1080, height: 2340)
    private static let middle = CGPoint(x: 540, y: 1170)

    private var fingers: TwoFingers {
        var fingers = TwoFingers(screen: Self.screen)
        fingers.density = 378
        return fingers
    }

    /// One entry for each time that both fingers did the same.
    private func pairs(_ out: [TwoFingers.Finger]) -> [(action: ScrcpyControlEncoder.TouchAction, span: CGFloat, angle: CGFloat)] {
        stride(from: 0, to: out.count, by: 2).map {
            let (a, b) = (out[$0].point, out[$0 + 1].point)
            #expect(out[$0].action == out[$0 + 1].action && out[$0].pointerId != out[$0 + 1].pointerId)
            return (out[$0].action, hypot(b.x - a.x, b.y - a.y), atan2(b.y - a.y, b.x - a.x) * 180 / .pi)
        }
    }

    private func isOnScreen(_ out: [TwoFingers.Finger]) -> Bool {
        out.allSatisfy { (-0.01...1079.01).contains($0.point.x) && (-0.01...2339.01).contains($0.point.y) }
    }

    @Test("Zooming out starts wide enough for Android, which ignores fingers closer than 27 mm")
    func zoomOut() {
        var hand = fingers
        #expect(hand.least > 401 && hand.least < 402)
        #expect(hand.handle(.pinch, .began, location: Self.middle, amount: 0).isEmpty)
        var out: [TwoFingers.Finger] = []
        for _ in 0..<50 { out += hand.handle(.pinch, .changed, location: .zero, amount: -0.02) }
        let steps = pairs(out)
        // To 36% in all, without lifting.
        #expect(steps.filter { $0.action == .down }.count == 1 && steps.allSatisfy { $0.span >= hand.least })
        #expect(steps.last!.span / steps[0].span < 0.37)
        #expect(isOnScreen(out))
        #expect(pairs(hand.handle(.pinch, .ended, location: .zero, amount: 0)).map(\.action) == [.up])
        #expect(hand.handle(.pinch, .changed, location: .zero, amount: 0.1).isEmpty)
    }

    @Test("Fingers that reach the edge lift and spread again")
    func zoomIn() {
        var hand = fingers
        var out = hand.handle(.pinch, .began, location: Self.middle, amount: 0.05)
        for _ in 0..<60 { out += hand.handle(.pinch, .changed, location: .zero, amount: 0.05) }
        out += hand.handle(.pinch, .ended, location: .zero, amount: 0)
        let steps = pairs(out)
        #expect(steps.filter { $0.action == .down }.count >= 2)
        #expect(steps.filter { $0.action == .down }.count == steps.filter { $0.action == .up }.count)
        #expect(steps.allSatisfy { $0.span >= hand.least - 0.01 } && isOnScreen(out))
    }

    @Test("A rotation turns the fingers against the clock at the same distance, also in a corner",
          arguments: [middle, CGPoint(x: 3, y: 2330)])
    func rotation(at pointer: CGPoint) {
        var hand = fingers
        var out = hand.handle(.rotation, .began, location: pointer, amount: 10)
        for _ in 0..<35 { out += hand.handle(.rotation, .changed, location: .zero, amount: 10) }
        let steps = pairs(out)
        #expect(steps.filter { $0.action == .down }.count == 1 && isOnScreen(out))
        #expect(steps.allSatisfy { abs($0.span - steps[0].span) < 0.01 })
        // Upwards is a smaller y on the phone, so the right finger goes to a negative angle.
        #expect(abs(steps[1].angle + 10) < 0.01 && abs(steps[9].angle + 90) < 0.01)
    }

    @Test("A pinch and a rotation at once are one touch, until both have ended")
    func both() {
        var hand = fingers
        var out = hand.handle(.pinch, .began, location: Self.middle, amount: 0.1)
        out += hand.handle(.rotation, .began, location: .zero, amount: 5)
        out += hand.handle(.pinch, .changed, location: .zero, amount: 0.1)
        #expect(hand.handle(.pinch, .ended, location: .zero, amount: 0).isEmpty)
        out += hand.handle(.rotation, .changed, location: .zero, amount: 5)
        out += hand.handle(.rotation, .ended, location: .zero, amount: 0)
        #expect(pairs(out).map(\.action) == [.down, .move, .move, .move, .move, .up])
    }

    @Test("A small display still gets a pinch")
    func small() {
        var hand = TwoFingers(screen: CGSize(width: 320, height: 320))
        var out = hand.handle(.pinch, .began, location: CGPoint(x: 1, y: 1), amount: -0.05)
        for _ in 0..<20 { out += hand.handle(.pinch, .changed, location: .zero, amount: -0.05) }
        #expect(out.allSatisfy { (-0.01...319.01).contains($0.point.x) && (-0.01...319.01).contains($0.point.y) })
    }
}
