import AppKit
import ImageIO
@testable import MirrorDesk
@testable import MirrorLink
import UniformTypeIdentifiers

/// Pictures and answers for the App Switcher, as a phone would send them.
enum SwitcherSamples {
    static func file(_ type: UTType, width: Int, height: Int, _ draw: (CGContext) -> Void) -> Data {
        let data = NSMutableData()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return Data() }
        draw(context)
        if let image = context.makeImage() { CGImageDestinationAddImage(target, image, nil) }
        CGImageDestinationFinalize(target)
        return data as Data
    }

    /// Something like an app: a bar, lines and a button.
    static func screen(hue: CGFloat, width: Int = 800, height: Int = 500) -> Data {
        file(.jpeg, width: width, height: height) { context in
            func fill(_ saturation: CGFloat, _ brightness: CGFloat, _ x: Int, _ y: Int, _ w: Int, _ h: Int) {
                context.setFillColor(NSColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1).cgColor)
                context.fill(CGRect(x: x, y: y, width: w, height: h))
            }
            fill(0.06, 0.98, 0, 0, width, height)
            fill(0.55, 0.75, 0, height - 60, width, 60)
            for line in 0..<6 { fill(0.12, 0.85, 40, 60 + line * 60, width / 2 + line * 37 % 200, 22) }
            fill(0.7, 0.9, width - 110, 40, 70, 70)
        }
    }

    static func icon(hue: CGFloat) -> Data {
        file(.png, width: 96, height: 96) { context in
            context.setFillColor(NSColor(hue: hue, saturation: 0.7, brightness: 0.85, alpha: 1).cgColor)
            context.fillEllipse(in: CGRect(x: 2, y: 2, width: 92, height: 92))
        }
    }

    static func info(_ task: UInt32, _ name: String, visible: Bool = false, request: UInt32) -> LinkSession.TaskAnswer {
        .info(TaskInfo(request: request, task: task, app: "com.example.\(name.lowercased())", label: name, visible: visible, hasPicture: true))
    }

    static func picture(_ request: GetTaskPicture, hue: CGFloat) -> LinkSession.TaskAnswer {
        .picture(TaskPicture(request: request.request, task: request.task, width: 800, height: 500, jpeg: screen(hue: hue), icon: icon(hue: hue)))
    }

    /// What an app that blocks screenshots gives.
    static func noPicture(_ request: GetTaskPicture) -> LinkSession.TaskAnswer {
        .picture(TaskPicture(request: request.request, task: request.task, width: 0, height: 0, jpeg: Data(), icon: icon(hue: 0.9)))
    }
}

/// Answers a model as the phone does, and remembers what it was asked.
@MainActor
final class SwitcherFakePhone {
    var names: [String]
    /// Tasks without a picture.
    var blocked: Set<UInt32> = []
    var visibleFirst = true
    var answers = true
    private(set) var asked: [TaskRequest] = []
    private weak var model: SwitcherModel?

    init(_ model: SwitcherModel, _ names: [String]) {
        self.names = names
        self.model = model
        model.ask = { [weak self] in self?.answer($0) }
    }

    var commands: [TaskCommand] { asked.compactMap { if case .command(let command) = $0 { command } else { nil } } }
    var pictures: [GetTaskPicture] { asked.compactMap { if case .picture(let get) = $0 { get } else { nil } } }

    private func answer(_ request: TaskRequest) {
        asked.append(request)
        guard answers else { return }
        // Later, as over a network.
        Task { @MainActor [weak self] in self?.send(request) }
    }

    func send(_ request: TaskRequest) {
        guard let model else { return }
        switch request {
        case .list(let list):
            for (index, name) in names.enumerated() {
                model.received(SwitcherSamples.info(UInt32(10 + index), name, visible: index == 0 && visibleFirst, request: list.request))
            }
            model.received(.list(TaskList(request: list.request, outcome: .done, count: UInt8(names.count), detail: "")))
        case .picture(let get):
            model.received(blocked.contains(get.task) ? SwitcherSamples.noPicture(get)
                : SwitcherSamples.picture(get, hue: CGFloat(get.task % 10) * 0.23))
        case .command(let command):
            model.received(.result(TaskResult(request: command.request, task: command.task, outcome: .done, detail: "")))
        }
    }
}

/// `linkEventually` for a condition on the main actor.
/// In a full run all tests on the main actor take turns, and a card's picture needs several turns, so 20 s were too few.
@MainActor
func mainEventually(_ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(50)
    while Date() < end, !condition() { try? await Task.sleep(for: .milliseconds(2)) }
    return condition()
}
