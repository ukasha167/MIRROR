import AppKit
import Testing
@testable import MirrorDesk

/// Urdu reads from the right. What the app places by itself has to turn too.
@MainActor
@Suite("Right to left")
struct DirectionTests {
    @Test("A place counts from the other end")
    func turned() {
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
        let place = CGRect(x: 10, y: 2, width: 30, height: 5)
        view.userInterfaceLayoutDirection = .leftToRight
        #expect(view.turned(place) == place)
        view.userInterfaceLayoutDirection = .rightToLeft
        #expect(view.turned(place) == CGRect(x: 60, y: 2, width: 30, height: 5))
        #expect(view.turned(place, in: 50).minX == 10)
    }

    /// The drawer comes out at the right in every language.
    @Test("The toolbar's buttons stay over the phone when the drawer opens", arguments: [NSUserInterfaceLayoutDirection.leftToRight, .rightToLeft])
    func toolbar(direction: NSUserInterfaceLayoutDirection) throws {
        let toolbar = ToolbarView(buttons: [.shelf, .recents, .home])
        func turn(_ view: NSView) {
            view.userInterfaceLayoutDirection = direction
            view.subviews.forEach(turn)
        }
        turn(toolbar)
        func places() throws -> [CGFloat] {
            toolbar.layoutSubtreeIfNeeded()
            return try [#require(toolbar.phoneButtons.first), toolbar.windowButtons].map { $0.convert($0.bounds, to: toolbar).minX }
        }
        toolbar.setFrameSize(CGSize(width: 360, height: 36))
        let before = try places()
        toolbar.drawer = 248
        toolbar.setFrameSize(CGSize(width: 608, height: 36))
        #expect(try places() == before)
        #expect((before[0] < before[1]) == (direction == .rightToLeft))
    }
}
