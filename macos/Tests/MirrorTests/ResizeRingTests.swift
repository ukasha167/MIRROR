import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

@MainActor
@Suite("Resizing at the phone's edge", .timeLimit(.minutes(1)))
struct ResizeRingTests {
    private static let picture = CGRect(x: 6, y: 6, width: 340, height: 740)

    private func sides(_ x: CGFloat, _ y: CGFloat) -> ResizeSides? { ResizeSides(at: CGPoint(x: x, y: y), picture: Self.picture, corner: 47) }

    @Test("The band is on the phone's outline: its sides, its bottom and its round corners, but not its top")
    func band() {
        for x in [0, 6, 8] as [CGFloat] { #expect(sides(x, 400) == ResizeSides(x: -1)) }
        #expect(sides(345, 400) == ResizeSides(x: 1) && sides(170, 7) == ResizeSides(y: -1))
        // Inside, the phone gets the click.
        for point in [(12, 400), (170, 12), (30, 30), (170, 400)] as [(CGFloat, CGFloat)] { #expect(sides(point.0, point.1) == nil) }
        // The middle of the lower left curve, and the corner of the window, which is far from the phone.
        let curve = 6 + 47 * (1 - CGFloat(0.5).squareRoot())
        #expect(sides(curve, curve) == ResizeSides(x: -1, y: -1) && sides(352 - curve, curve) == ResizeSides(x: 1, y: -1))
        #expect(sides(0, 0) == nil)
        #expect(sides(170, 746) == nil && sides(170, 750) == nil)
        #expect(sides(curve, 752 - curve) == ResizeSides(x: -1, y: 1))
    }

    @Test("A pull keeps the other side of the window in its place")
    func frames() {
        let start = CGRect(x: 100, y: 100, width: 352, height: 782)
        let same: (CGSize) -> CGSize = { $0 }
        #expect(ResizeSides(x: -1).frame(from: start, by: CGVector(dx: -20, dy: 5), allowed: same) == CGRect(x: 80, y: 100, width: 372, height: 782))
        #expect(ResizeSides(x: 1, y: -1).frame(from: start, by: CGVector(dx: 20, dy: -30), allowed: same) == CGRect(x: 100, y: 70, width: 372, height: 812))
        // The shape makes it higher: the top stays.
        #expect(ResizeSides(x: 1).frame(from: start, by: CGVector(dx: 20, dy: 0)) { CGSize(width: $0.width, height: 826) } == CGRect(x: 100, y: 56, width: 372, height: 826))
    }

    @Test("The mouse resizes the Dock app's window at the phone's edge, and the window keeps its own corners")
    func pulls() throws {
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: "Phone"), adbPath: "", serverPath: "", mode: .defaultDesk, phoneShape: true,
            phoneSize: CGSize(width: 411, height: 891), isMain: true, session: MirrorWindowStatusTests.FakeSession(followsPhone: true, hasHome: true, hasTasks: true))
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        window.sizeDeskWindow()
        window.phoneLearned(name: nil, size: nil, resizes: false)
        defer { window.close() }
        let chrome = window.chrome, old = window.window.frame
        chrome.layoutSubtreeIfNeeded()
        #expect(chrome.toolbar.corner == ChromeLayout.windowCorner && chrome.picture.layer?.cornerRadius == chrome.phoneCorner && chrome.phoneCorner > 30)
        let edge = CGPoint(x: chrome.picture.frame.maxX - 1, y: old.height / 2)
        #expect(chrome.superview?.hitTest(edge) === chrome.resizer)
        #expect(chrome.superview?.hitTest(CGPoint(x: edge.x - 6, y: edge.y)) !== chrome.resizer)
        func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent { TestHome.mouse(type, point, at: 1, in: window.window) }
        chrome.resizer.mouseDown(with: event(.leftMouseDown, edge))
        chrome.resizer.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: edge.x + 40, y: edge.y)))
        chrome.resizer.mouseUp(with: event(.leftMouseUp, CGPoint(x: edge.x + 40, y: edge.y)))
        #expect(window.window.frame.width == old.width + 40 && window.window.frame.minX == old.minX && window.window.frame.maxY == old.maxY)
    }
}
