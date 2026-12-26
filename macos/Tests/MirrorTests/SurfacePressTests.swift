import AppKit
import Testing
@testable import MirrorRenderer

@MainActor
struct SurfacePressTests {
    private let sent = LinkBox<[Data]>([])
    private let view = MirrorSurfaceView(frame: CGRect(x: 0, y: 0, width: 100, height: 200))

    init() {
        // Two phone pixels to a point.
        view.videoSize = CGSize(width: 200, height: 400)
        view.onControl = { [sent] message in sent.edit { $0.append(message) } }
    }

    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat = 50, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 100), modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// Byte 1 of a touch: 0 down, 1 up, 2 move, 3 cancel, 7 hover, 10 hover ends.
    private var actions: [UInt8] { sent.value.map { $0[1] } }
    /// Bytes 28 to 31 are the buttons. The first bit is a hard press.
    private var hard: [Bool] { sent.value.map { $0[28] == 0x80 } }

    @Test("A right-click presses hard, and its finger stays down for the time of a long press")
    func rightClick() async throws {
        let start = ContinuousClock.now
        view.rightMouseDown(with: try mouse(.rightMouseDown))
        view.rightMouseUp(with: try mouse(.rightMouseUp))
        #expect(actions == [0])
        #expect(await linkEventually { sent.value.count == 3 })
        #expect(actions == [0, 2, 1] && hard == [false, true, false])
        #expect(ContinuousClock.now - start >= .milliseconds(550))
        // A finger, not the mouse, or the phone would see a button.
        #expect(sent.value.allSatisfy { $0[2..<10] == Data([255, 255, 255, 255, 255, 255, 255, 254]) })
    }

    @Test("A held right button drags after the long press, and not before")
    func rightDrag() async throws {
        view.rightMouseDown(with: try mouse(.rightMouseDown))
        view.rightMouseDragged(with: try mouse(.rightMouseDragged, 60))
        #expect(actions == [0])
        #expect(await linkEventually { await view.isLongPress })
        view.rightMouseDragged(with: try mouse(.rightMouseDragged, 70))
        view.rightMouseUp(with: try mouse(.rightMouseUp, 70))
        #expect(actions == [0, 2, 2, 1])
    }

    @Test("A click with Control is a right-click")
    func controlClick() async throws {
        view.mouseDown(with: try mouse(.leftMouseDown, 50, .control))
        view.mouseUp(with: try mouse(.leftMouseUp, 50, .control))
        #expect(actions == [0])
        #expect(await linkEventually { sent.value.count == 3 })
        #expect(actions == [0, 2, 1])
    }

    @Test("A click right after a right-click cancels its finger, so the phone sees no tap")
    func clickAfter() async throws {
        view.rightMouseDown(with: try mouse(.rightMouseDown))
        view.rightMouseUp(with: try mouse(.rightMouseUp))
        view.mouseDown(with: try mouse(.leftMouseDown))
        view.mouseUp(with: try mouse(.leftMouseUp))
        #expect(actions == [0, 3, 0, 1])
        try await Task.sleep(for: .milliseconds(700))
        #expect(actions.count == 4)
    }

    @Test("A force click turns the click into a hard press, but not a drag or a click that is over")
    func force() async throws {
        view.mouseDown(with: try mouse(.leftMouseDown))
        view.forceClick()
        view.forceClick()
        view.mouseUp(with: try mouse(.leftMouseUp))
        #expect(await linkEventually { sent.value.count == 3 })
        #expect(actions == [0, 2, 1] && hard == [false, true, false])

        sent.edit { $0 = [] }
        view.forceClick()
        view.mouseDown(with: try mouse(.leftMouseDown))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 60))
        view.forceClick()
        view.mouseUp(with: try mouse(.leftMouseUp, 60))
        #expect(actions == [0, 2, 1] && hard == [false, false, false])
    }

    @Test("A force click at the edge, where a click waits, reaches the phone from its beginning")
    func forceAtEdge() async throws {
        view.onBackSwipe = { _ in }
        view.takesBackSwipes = true
        view.mouseDown(with: try mouse(.leftMouseDown, 5))
        #expect(actions.isEmpty)
        view.forceClick()
        view.mouseUp(with: try mouse(.leftMouseUp, 5))
        #expect(await linkEventually { sent.value.count == 3 })
        #expect(actions == [0, 2, 1])
    }

    @Test("Two fingers that move while they click do not scroll")
    func shakyClick() throws {
        view.rightMouseDown(with: try mouse(.rightMouseDown))
        view.scroll(.began, at: CGPoint(x: 50, y: 100), by: .zero, time: 0)
        view.scroll(.changed, at: CGPoint(x: 50, y: 100), by: CGVector(dx: 0, dy: 30), time: 0)
        #expect(actions == [0])
    }

    @Test("The pointer hovers once per place, and leaves before a click, a scroll and at the edge of the picture")
    func hover() throws {
        let point = CGPoint(x: 50, y: 100)
        view.hover(at: point)
        view.hover(at: point)
        #expect(actions == [7])
        view.mouseDown(with: try mouse(.leftMouseDown))
        view.mouseUp(with: try mouse(.leftMouseUp))
        #expect(actions == [7, 10, 0, 1])
        view.hover(at: point)
        view.scroll(.began, at: point, by: .zero, time: 0)
        view.scroll(.ended, at: point, by: .zero, time: 0)
        #expect(actions.dropFirst(4) == [7, 10, 0, 1])
        view.hover(at: point)
        view.hover(at: CGPoint(x: 300, y: 100))
        view.hover(at: CGPoint(x: 310, y: 100))
        #expect(actions.dropFirst(8) == [7, 10])
        // The end of a hover names the second button, or the server keeps a finger on the display.
        #expect(sent.value.last?[24..<28] == Data([0, 0, 0, 2]))
    }
}
