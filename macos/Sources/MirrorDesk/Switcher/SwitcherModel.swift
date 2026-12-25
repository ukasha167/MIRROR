import CoreGraphics
import Foundation
import MirrorLink

/// What the App Switcher knows: the apps on the window's display, front first, their pictures while it
/// is open, and which one is selected. It asks for one picture at a time, so that a ping never waits
/// behind more than one.
@MainActor
final class SwitcherModel {
    struct Card: Identifiable {
        enum Picture {
            case waiting
            /// The app blocks screenshots, or Android has none.
            case none
            case ready(CGImage)
        }

        let id: UInt32
        let package: String
        let name: String
        let isVisible: Bool
        var picture: Picture
        var icon: CGImage?
    }

    enum State { case closed, loading, open }

    enum Change: Equatable {
        /// The cards arrived.
        case opened
        case picture(Int)
        case selected
        case removed(Int)
        /// `chosen` is the task that comes to the front.
        case closed(chosen: UInt32?)
    }

    private(set) var state = State.closed
    private(set) var cards: [Card] = []
    private(set) var selected = 0
    /// How long an answer may take. Nothing comes when the connection breaks.
    var answerLimit = Duration.seconds(3)

    var ask: (TaskRequest) -> Void = { _ in }
    /// Runs after the change. For `closed` and `removed` the card is gone already.
    var onChange: (Change) -> Void = { _ in }
    /// The app comes to the front.
    var onChoose: (Card) -> Void = { _ in }
    /// The app ends.
    var onEnd: (Card) -> Void = { _ in }
    /// The last app is gone, and the switcher closes next.
    var onEmpty: () -> Void = {}
    /// The phone cannot do this. The switcher closes.
    var onMissing: () -> Void = {}

    /// Numbers all requests. Answers to older ones are ignored.
    private var lastRequest: UInt32 = 0
    private var listRequest: UInt32 = 0
    private var listed: [TaskInfo] = []
    private var pictureRequest: (number: UInt32, task: UInt32)?
    private var limit: Task<Void, Never>?

    func open() {
        guard state == .closed else { return }
        state = .loading
        askForList()
    }

    func close() { close(chosen: nil) }

    private func close(chosen: UInt32?) {
        guard state != .closed else { return }
        state = .closed
        limit?.cancel()
        pictureRequest = nil
        listed = []
        // Gives the pictures back.
        cards = []
        onChange(.closed(chosen: chosen))
    }

    // MARK: - What the user does

    func select(_ index: Int) {
        guard cards.indices.contains(index), index != selected else { return }
        selected = index
        onChange(.selected)
    }

    func moveSelection(by step: Int) {
        guard !cards.isEmpty else { return }
        select(min(max(selected + step, 0), cards.count - 1))
    }

    func choose(_ index: Int) {
        guard cards.indices.contains(index) else { return }
        let card = cards[index]
        bringHere(card.id)
        onChoose(card)
        close(chosen: card.id)
    }

    /// The app comes to the front of this display, also from the phone's own screen.
    func bringHere(_ task: UInt32) {
        ask(.command(TaskCommand(request: nextRequest(), task: task, action: .bringToFront)))
    }

    func end(_ index: Int) {
        guard cards.indices.contains(index) else { return }
        let card = cards[index]
        ask(.command(TaskCommand(request: nextRequest(), task: card.id, action: .end)))
        onEnd(card)
        remove(index)
    }

    private func remove(_ index: Int) {
        cards.remove(at: index)
        if selected > index || selected == cards.count { selected = max(0, selected - 1) }
        onChange(.removed(index))
        guard cards.isEmpty else { return }
        // First: the picture under the switcher still shows the app that ended.
        onEmpty()
        close()
    }

    // MARK: - What the phone says

    func received(_ answer: LinkSession.TaskAnswer) {
        guard state != .closed else { return }
        switch answer {
        case .info(let info):
            if info.request == listRequest { listed.append(info) }
        case .list(let list):
            if list.request == listRequest { receivedList(list) }
        case .picture(let picture):
            guard let waiting = pictureRequest, waiting == (picture.request, picture.task) else { return }
            decode(picture)
        case .result(let result):
            receivedResult(result)
        }
    }

    private func receivedList(_ list: TaskList) {
        limit?.cancel()
        let infos = listed
        listed = []
        switch list.outcome {
        case .done where infos.count == Int(list.count): break
        case .notSupported:
            close()
            return onMissing()
        // Half a list came over a connection that broke in between.
        case .done, .failed, .notOnDisplay: return close()
        }
        let old = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // One card for each task: a second one would wait for its picture for ever.
        var seen: Set<UInt32> = []
        cards = infos.filter { seen.insert($0.task).inserted }.map { info in
            Card(id: info.task, package: info.app, name: info.label.isEmpty ? info.app : info.label, isVisible: info.visible,
                 picture: old[info.task]?.picture ?? .waiting, icon: old[info.task]?.icon)
        }
        // As with Command-Tab: Return goes to the app before this one.
        selected = cards.count > 1 && cards[0].isVisible ? 1 : 0
        state = .open
        pictureRequest = nil
        onChange(.opened)
        askForPicture()
    }

    private func receivedResult(_ result: TaskResult) {
        let isPicture = pictureRequest.map { $0 == (result.request, result.task) } ?? false
        if isPicture {
            pictureRequest = nil
            show(nil, icon: nil, of: result.task)
        }
        switch result.outcome {
        case .done, .notSupported: break
        case .notOnDisplay: if let index = index(of: result.task) { remove(index) }
        // The card is gone while its app still runs.
        case .failed: if !isPicture { return askForList() }
        }
        askForPicture()
    }

    private func index(of task: UInt32) -> Int? { cards.firstIndex { $0.id == task } }

    // MARK: - Asking

    private func nextRequest() -> UInt32 {
        lastRequest &+= 1
        return lastRequest
    }

    private func askForList() {
        listRequest = nextRequest()
        listed = []
        ask(.list(ListTasks(request: listRequest)))
        wait { $0.close() }
    }

    private func askForPicture() {
        guard state == .open, pictureRequest == nil, let card = cards.first(where: \.isWaiting) else { return }
        let request = nextRequest()
        pictureRequest = (request, card.id)
        ask(.picture(GetTaskPicture(request: request, task: card.id)))
        wait { model in
            model.pictureRequest = nil
            model.show(nil, icon: nil, of: card.id)
            model.askForPicture()
        }
    }

    private func wait(_ giveUp: @escaping (SwitcherModel) -> Void) {
        limit?.cancel()
        limit = Task { [weak self, answerLimit] in
            do { try await Task.sleep(for: answerLimit) } catch { return }
            if let self, !Task.isCancelled { giveUp(self) }
        }
    }

    /// Decoding takes some ms, which the main thread needs for the animation.
    private func decode(_ message: TaskPicture) {
        limit?.cancel()
        Task { [weak self] in
            let (picture, icon) = await Task.detached(priority: .userInitiated) {
                (PhonePicture.jpeg(message), PhonePicture.icon(message.icon))
            }.value
            guard let self, let waiting = pictureRequest, waiting == (message.request, message.task) else { return }
            pictureRequest = nil
            show(picture, icon: icon, of: message.task)
            askForPicture()
        }
    }

    private func show(_ picture: CGImage?, icon: CGImage?, of task: UInt32) {
        guard let index = index(of: task) else { return }
        cards[index].picture = picture.map { .ready($0) } ?? .none
        if let icon { cards[index].icon = icon }
        onChange(.picture(index))
    }
}

extension SwitcherModel.Card {
    var isWaiting: Bool { if case .waiting = picture { true } else { false } }
    var image: CGImage? { if case .ready(let image) = picture { image } else { nil } }
}
