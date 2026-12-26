import CoreGraphics
import Foundation
import MirrorLink
import Testing
@testable import MirrorRenderer

@MainActor
struct TouchpadScrollTests {
    typealias Step = TouchpadScroller.Step
    private let sent = LinkBox<[TouchpadScroll]>([])
    private let pairs = LinkBox<[TouchPair]>([])
    private let old = LinkBox<[Data]>([])
    private let view = MirrorSurfaceView(frame: CGRect(x: 0, y: 0, width: 100, height: 200))

    init() {
        // Two phone pixels to a point.
        view.videoSize = CGSize(width: 200, height: 400)
        view.onControl = { [old] message in old.edit { $0.append(message) } }
    }

    private func useTouchpad() {
        view.onTrackpad = { [sent, pairs, old] step, messages in
            switch step {
            case .scroll(let step): sent.edit { $0.append(step) }
            case .pair(let step): pairs.edit { $0.append(step) }
            case .back: break
            }
            old.edit { $0 += messages }
        }
    }

    private func scroll(_ phase: TrackpadScrollTranslator.Phase, _ dx: CGFloat = 0, _ dy: CGFloat = 0, at time: TimeInterval = 0) {
        view.scroll(phase, at: CGPoint(x: 50, y: 100), by: CGVector(dx: dx, dy: dy), time: time)
    }

    @Test("A scroll goes out in phone pixels with the Mac's times, also far past the edge of the picture")
    func steps() {
        useTouchpad()
        scroll(.began, at: 10)
        scroll(.changed, 0, -10, at: 10.008)
        scroll(.changed, 0, -500.25, at: 10.016)
        scroll(.ended, at: 10.5)
        #expect(sent.value.map(\.action) == [.begin, .move, .move, .end])
        // 1/256 of a pixel: 20 pixels, then 1000.5.
        let distances: [Int32] = [0, -5120, -256_128, 0]
        #expect(sent.value.map { Int32(bitPattern: $0.dy) } == distances)
        let times: [UInt64] = [10_000, 10_008, 10_016, 10_500]
        #expect(sent.value.map(\.timeMs) == times)
        for step in sent.value {
            #expect([step.x, step.y, step.width, step.height] == [100, 200, 200, 400])
            // Begin carries the distance that Android ignores: 8 dp at 420 dpi, and one pixel.
            #expect(step.dx == (step.action == .begin ? 22 * 256 : 0))
        }
    }

    @Test("The same finger drag goes along for an older helper")
    func oldHelper() {
        func play() {
            scroll(.began)
            for _ in 0..<30 { scroll(.changed, 1, -9) }
            scroll(.ended)
        }
        play()
        let alone = old.value
        old.edit { $0 = [] }
        useTouchpad()
        play()
        #expect(alone.count > 30 && old.value == alone)
    }

    @Test("A pinch cancels a scroll, and no scroll starts until it ends")
    func pinchTakesOver() {
        useTouchpad()
        scroll(.began)
        scroll(.changed, 0, -10)
        let at = CGPoint(x: 50, y: 100)
        view.move(.pinch, .began, at: at, by: 0.1, time: 2)
        scroll(.changed, 0, -10)
        #expect(sent.value.map(\.action) == [.begin, .move, .stop])
        view.move(.pinch, .ended, at: at, by: 0, time: 3)
        #expect(pairs.value.map(\.action) == [.begin, .move, .move, .end])
        #expect(pairs.value.map(\.timeMs) == [2000, 2000, 2000, 3000])
        scroll(.changed, 0, -10)
        #expect(sent.value.count == 5)
    }

    @Test("A mouse wheel stays a wheel")
    func wheel() {
        useTouchpad()
        scroll(.none, 0, 1)
        #expect(sent.value.isEmpty && old.value.count == 1 && old.value[0][0] == 3)
    }

    @Test("Fingers that rest stop a fling, once, and only after a scroll")
    func rest() {
        var scroller = TouchpadScroller()
        #expect(scroller.handle(.rest, by: .zero).isEmpty)
        _ = scroller.handle(.began, by: .zero)
        #expect(scroller.handle(.ended, by: .zero) == [Step(action: .end)])
        #expect(scroller.handle(.momentum, by: CGVector(dx: 0, dy: 9)).isEmpty)
        #expect(scroller.handle(.rest, by: .zero) == [Step(action: .stop)])
        #expect(scroller.handle(.rest, by: .zero).isEmpty)
        // Fingers that rested and went up again.
        #expect(scroller.handle(.cancelled, by: .zero).isEmpty)
    }

    @Test("A cancelled scroll does not fling. One that began outside the picture begins with its first step")
    func cancelled() {
        var scroller = TouchpadScroller()
        let step = CGVector(dx: 0, dy: 20)
        #expect(scroller.handle(.changed, by: step) == [Step(action: .begin), Step(action: .move, delta: step)])
        #expect(scroller.handle(.cancelled, by: .zero) == [Step(action: .stop)])
        #expect(scroller.handle(.rest, by: .zero).isEmpty)
    }

    @Test("Distances have a sign and a limit")
    func fixed() {
        #expect(TouchpadScroller.fixed(1.5) == 384)
        #expect(TouchpadScroller.fixed(-1.5) == 0xffff_fe80)
        #expect(TouchpadScroller.fixed(-.infinity) == UInt32(bitPattern: -256_000_000))
    }
}
