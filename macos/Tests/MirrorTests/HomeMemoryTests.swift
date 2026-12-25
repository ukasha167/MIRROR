import Testing
@testable import MirrorRenderer

@MainActor
@Suite("The last look of Home")
struct HomeMemoryTests {
    private func look(_ memory: HomeMemory, moved: Bool, at time: Double) throws {
        let picture = try MirrorFrameSinkTests.picture(moved: moved)
        memory.looked(picture, try #require(PictureSample(picture)), at: time)
    }

    private func isMoved(_ memory: HomeMemory) throws -> Bool? {
        let other = try #require(PictureSample(try MirrorFrameSinkTests.picture(moved: true)))
        return memory.last.map { $0.sample.change(from: other) == 0 }
    }

    @Test("Only a picture that stood still counts, and an app that opens over Home does not")
    func rests() throws {
        let memory = HomeMemory()
        try look(memory, moved: false, at: 0)
        #expect(memory.last == nil)
        memory.front(isHome: true, at: 1)
        // The app's last picture, then Home.
        try look(memory, moved: false, at: 1.1)
        try look(memory, moved: true, at: 1.3)
        #expect(memory.last == nil)
        // The app grows over it.
        try look(memory, moved: false, at: 5)
        memory.front(isHome: false, at: 5.1)
        #expect(try isMoved(memory) == true)
        try look(memory, moved: false, at: 9)
        memory.front(isHome: true, at: 10)
        #expect(try isMoved(memory) == true)
    }

    @Test("The app list over Home is not Home")
    func covered() throws {
        let memory = HomeMemory()
        memory.front(isHome: true, at: 0)
        try look(memory, moved: true, at: 0)
        try look(memory, moved: false, at: 3)
        memory.front(isHome: false, at: 9)
        #expect(try isMoved(memory) == true)
    }
}
