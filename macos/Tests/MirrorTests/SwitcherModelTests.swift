import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink

@MainActor
@Suite("App Switcher: cards, pictures and what the phone answers", .timeLimit(.minutes(1)))
struct SwitcherModelTests {
    private let model = SwitcherModel()

    private func opened(_ names: [String]) async -> SwitcherFakePhone {
        let phone = SwitcherFakePhone(model, names)
        model.open()
        #expect(await mainEventually { model.state == .open })
        return phone
    }

    @Test("Asks for one picture at a time, front app first, and holds them only while it is open")
    func pictures() async throws {
        let phone = SwitcherFakePhone(model, ["Mail", "Maps", "Bank"])
        phone.blocked = [12]
        phone.answers = false
        model.open()
        phone.send(try #require(phone.asked.first))
        #expect(model.cards.map(\.name) == ["Mail", "Maps", "Bank"] && model.selected == 1)
        for count in 1...3 {
            #expect(await mainEventually { phone.pictures.count == count })
            #expect(phone.pictures.last?.task == UInt32(9 + count))
            phone.send(.picture(try #require(phone.pictures.last)))
        }
        #expect(await mainEventually { model.cards.allSatisfy { !$0.isWaiting } })
        #expect(model.cards.map { $0.image?.width } == [800, 800, nil] && model.cards.allSatisfy { $0.icon?.width == 96 })
        #expect(phone.pictures.count == 3)
        model.close()
        #expect(model.cards.isEmpty && model.state == .closed)
    }

    @Test("Switching and ending name the task. After the last app the switcher closes")
    func commands() async {
        var phone = await opened(["Mail", "Maps"])
        var chosen: [String] = [], ended: [String] = [], empty = 0
        model.onChoose = { chosen.append($0.name) }
        model.onEnd = { ended.append($0.name) }
        model.onEmpty = { empty += 1 }
        model.choose(1)
        #expect(phone.commands.map(\.task) == [11] && phone.commands.map(\.action) == [.bringToFront])
        #expect(chosen == ["Maps"] && model.state == .closed)

        phone = await opened(["Mail", "Maps"])
        model.end(0)
        #expect(model.cards.map(\.name) == ["Maps"] && model.selected == 0 && empty == 0)
        model.end(0)
        #expect(phone.commands.map(\.task) == [10, 11] && phone.commands.allSatisfy { $0.action == .end })
        #expect(ended == ["Mail", "Maps"] && empty == 1 && model.state == .closed)
        model.choose(0)
        model.end(5)
        #expect(phone.commands.count == 2)
    }

    @Test("A task that is no longer on the display loses its card. After another refusal the list comes again")
    func refusals() async throws {
        let phone = await opened(["Mail", "Maps", "Bank"])
        #expect(await mainEventually { phone.pictures.count == 3 && model.cards.allSatisfy { !$0.isWaiting } })
        model.received(.result(TaskResult(request: 77, task: 11, outcome: .notOnDisplay, detail: "")))
        #expect(model.cards.map(\.name) == ["Mail", "Bank"])
        model.end(1)
        #expect(model.cards.count == 1)
        model.received(.result(TaskResult(request: 78, task: 12, outcome: .failed, detail: "no")))
        #expect(await mainEventually { model.cards.count == 3 })
        // Pictures that are here already stay.
        #expect(model.cards[0].image != nil && model.state == .open)
    }

    @Test("Answers to old questions, half a list and silence")
    func lateAnswers() async throws {
        let phone = SwitcherFakePhone(model, ["Mail"])
        phone.answers = false
        model.open()
        model.close()
        model.open()
        phone.send(phone.asked[0])
        #expect(model.state == .loading)
        phone.send(phone.asked[1])
        #expect(model.state == .open)
        model.close()

        model.open()
        model.received(.list(TaskList(request: 4, outcome: .done, count: 2, detail: "")))
        #expect(model.state == .closed)

        model.answerLimit = .milliseconds(50)
        model.open()
        #expect(await mainEventually { model.state == .closed })

        phone.names = ["Mail", "Maps"]
        let before = phone.pictures.count
        model.open()
        phone.send(try #require(phone.asked.last))
        #expect(model.state == .open)
        // No picture comes. The cards stay, and can be used.
        #expect(await mainEventually { model.cards.allSatisfy { !$0.isWaiting } })
        #expect(model.state == .open && phone.pictures.count == before + 2)
    }

    @Test("A task that is in the list twice gets one card and one question")
    func twice() async throws {
        let phone = SwitcherFakePhone(model, [])
        phone.answers = false
        model.open()
        for name in ["Mail", "Mail again"] { model.received(SwitcherSamples.info(10, name, visible: true, request: 1)) }
        model.received(.list(TaskList(request: 1, outcome: .done, count: 2, detail: "")))
        #expect(model.cards.map(\.name) == ["Mail"] && model.selected == 0)
        phone.send(.picture(try #require(phone.pictures.last)))
        #expect(await mainEventually { model.cards.allSatisfy { !$0.isWaiting } })
        #expect(phone.pictures.count == 1)
    }

    @Test("A phone without the calls says so once, and the switcher closes")
    func missing() {
        var missing = 0
        model.onMissing = { missing += 1 }
        model.open()
        model.received(.list(TaskList(request: 1, outcome: .notSupported, count: 0, detail: "")))
        #expect(missing == 1 && model.state == .closed)
    }

    @Test("Only a JPEG of the promised size, and not a huge one, is decoded")
    func hostilePictures() {
        func picture(_ width: Int, _ height: Int, _ data: Data) -> Bool {
            PhonePicture.jpeg(TaskPicture(request: 1, task: 1, width: UInt16(width), height: UInt16(height), jpeg: data, icon: Data())) != nil
        }
        let good = SwitcherSamples.screen(hue: 0.5)
        #expect(picture(800, 500, good))
        #expect(!picture(801, 500, good) && !picture(0, 0, good) && !picture(0, 0, Data()) && !picture(8, 8, Data([0xff, 0xd8, 1])))
        #expect(!picture(2000, 100, SwitcherSamples.screen(hue: 0.5, width: 2000, height: 100)))
        #expect(!picture(96, 96, SwitcherSamples.icon(hue: 0)))
        #expect(PhonePicture.icon(SwitcherSamples.icon(hue: 0)) != nil && PhonePicture.icon(good) == nil)
        #expect(PhonePicture.icon(SwitcherSamples.file(.png, width: 300, height: 300) { _ in }) == nil)
    }
}
