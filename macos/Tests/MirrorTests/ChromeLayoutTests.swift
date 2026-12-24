import CoreGraphics
import Testing
@testable import MirrorDesk

struct ChromeLayoutTests {
    private let phone = CGSize(width: 1080, height: 2340)

    @Test("The toolbar lies above the picture, and nothing moves when it shows")
    func window() {
        let bounds = CGRect(x: 0, y: 0, width: 345, height: 800)
        let (hidden, shown) = (ChromeLayout(bounds: bounds, isFullScreen: false, isShown: false), ChromeLayout(bounds: bounds, isFullScreen: false, isShown: true))
        #expect(hidden == shown)
        #expect(shown.picture == CGRect(x: 0, y: 0, width: 345, height: 748) && shown.toolbar == CGRect(x: 0, y: 756, width: 345, height: 44))
        #expect(shown.hover.contains(CGPoint(x: 5, y: 799)) && shown.hover.contains(CGPoint(x: 5, y: 721)) && !shown.hover.contains(CGPoint(x: 5, y: 719)))
    }

    @Test("In full screen the picture has the whole screen, and only its very top calls the toolbar")
    func fullScreen() {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let (hidden, shown) = (ChromeLayout(bounds: bounds, isFullScreen: true, isShown: false), ChromeLayout(bounds: bounds, isFullScreen: true, isShown: true))
        #expect(hidden.picture == bounds && hidden.corner == 0 && hidden.hover.height == 4)
        #expect(shown.hover.contains(shown.toolbar) && shown.toolbar == CGRect(x: 510, y: 848, width: 420, height: 44))
    }

    @Test("A dragged edge sets its own side, a corner the larger picture, and the shape stays", arguments: [
        // wanted size, expected width
        (CGSize(width: 360, height: 852), 360), (CGSize(width: 480, height: 852), 480), (CGSize(width: 369, height: 702), 300),
        (CGSize(width: 369, height: 1027), 450), (CGSize(width: 420, height: 800), 420), (CGSize(width: 350, height: 1027), 450),
        (CGSize(width: 100, height: 200), 240),
    ] as [(CGSize, CGFloat)])
    func drag(wanted: CGSize, width: CGFloat) {
        let size = ChromeLayout.drag(from: CGSize(width: 369, height: 852), to: wanted, shape: phone)
        #expect(size == CGSize(width: width, height: (width * 2340 / 1080).rounded() + ChromeLayout.strip))
    }

    @Test("Larger stops at the screen, smaller at the least size, and a window that is too large does not shrink on Larger")
    func scale() {
        let (screen, least) = (CGSize(width: 1440, height: 869), CGSize(width: 240, height: 100))
        func scaled(_ width: CGFloat, _ factor: CGFloat) -> CGSize {
            ChromeLayout.scaled(CGSize(width: width, height: width * 2), by: factor, least: least, screen: screen)
        }
        #expect(scaled(300, 1.1) == CGSize(width: 330, height: 660))
        #expect(scaled(400, 1.15).height == 817)
        #expect(scaled(500, 1.15) == CGSize(width: 500, height: 1000))
        #expect(scaled(250, 0.5) == CGSize(width: 240, height: 480) && scaled(200, 0.5).width == 200)
    }

    @Test("A window grows around its centre and stays on the screen")
    func place() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 869)
        let size = CGSize(width: 400, height: 600)
        #expect(ChromeLayout.place(size, around: CGRect(x: 500, y: 200, width: 200, height: 300), on: screen) == CGRect(x: 400, y: 50, width: 400, height: 600))
        #expect(ChromeLayout.place(size, around: CGRect(x: 1300, y: 600, width: 200, height: 300), on: screen).origin == CGPoint(x: 1040, y: 269))
    }
}
