import CoreGraphics
import Testing
@testable import MirrorDesk

@Suite("A drag of files over the picture")
struct DragInTests {
    private let a = CGPoint(x: 10, y: 20), b = CGPoint(x: 30, y: 40)

    @Test("The phone's drag starts in the corner, follows the pointer and drops")
    func whole() {
        var drag = DragIn(id: 1, at: a)
        #expect(drag.moved(to: b) == [])
        #expect(drag.phone(.ready) == [.press])
        #expect(drag.phone(.started) == [.move(b)])
        #expect(drag.moved(to: a) == [.move(a)])
        #expect(drag.dropped(at: b) == [.move(b), .release(b)])
        #expect(!drag.isOver && drag.phone(.accepted) == [.accepted] && drag.isOver)
        #expect(drag.timedOut() == [])
    }

    @Test("A drop before the phone is ready waits for it")
    func early() {
        var drag = DragIn(id: 1, at: a)
        #expect(drag.dropped(at: b) == [])
        #expect(drag.phone(.ready) == [.press])
        #expect(drag.phone(.started) == [.move(b), .release(b)])
        #expect(drag.phone(.refused) == [.download])
    }

    @Test("Files go to Download when the phone fails, before or after the drop, or says nothing")
    func fails() {
        var drag = DragIn(id: 1, at: a)
        _ = drag.phone(.ready)
        #expect(drag.phone(.failed) == [.takeBack])
        #expect(drag.moved(to: b) == [] && drag.dropped(at: b) == [.download])

        drag = DragIn(id: 2, at: a)
        _ = drag.dropped(at: b)
        #expect(drag.phone(.failed) == [.download])

        drag = DragIn(id: 3, at: a)
        _ = drag.dropped(at: b)
        #expect(drag.timedOut() == [.download])
        #expect(drag.phone(.refused) == [])
    }

    @Test("A pointer that leaves takes the drag back, also when the phone is late")
    func leaves() {
        var drag = DragIn(id: 1, at: a)
        _ = drag.phone(.ready)
        _ = drag.phone(.started)
        #expect(drag.left() == [.takeBack] && drag.isOver)

        drag = DragIn(id: 2, at: a)
        _ = drag.phone(.ready)
        #expect(drag.left() == [])
        #expect(drag.phone(.started) == [.takeBack] && drag.isOver)
    }

    @Test("An app that opens the file has taken it")
    func wanted() {
        var drag = DragIn(id: 1, at: a)
        #expect(drag.wanted() == [])
        _ = drag.phone(.ready)
        _ = drag.phone(.started)
        _ = drag.dropped(at: b)
        #expect(drag.wanted() == [.accepted] && drag.isOver)
    }
}
