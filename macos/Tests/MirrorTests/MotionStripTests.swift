import AppKit
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// Film strips of the animations. Set `MIRROR_RENDER` to a folder to look at them.
@MainActor
@Suite("Motion: film strips", .timeLimit(.minutes(1)))
struct MotionStripTests {
    private let size = CGSize(width: 338, height: 732)
    private let times: [CGFloat] = [0, 0.033, 0.067, 0.1, 0.15, 0.2, 0.3, 0.45]

    /// `step` moves the time on, and `layer` is drawn after each step.
    private func strip(_ name: String, _ layer: CALayer, advance: (CGFloat) -> Void) throws {
        let scale: CGFloat = 0.6, gap: CGFloat = 8
        let width = Int((size.width * scale + gap) * CGFloat(times.count)), height = Int(size.height * scale)
        var last: CGFloat = 0
        let file = SwitcherSamples.file(.png, width: width, height: height) { context in
            for (index, time) in times.enumerated() {
                advance(time - last)
                last = time
                context.saveGState()
                context.translateBy(x: CGFloat(index) * (size.width * scale + gap), y: 0)
                context.scaleBy(x: scale, y: scale)
                context.clip(to: CGRect(origin: .zero, size: size))
                context.setFillColor(CGColor(srgbRed: 0.35, green: 0.5, blue: 0.6, alpha: 1))
                context.fill(CGRect(origin: .zero, size: size))
                layer.render(in: context)
                context.restoreGState()
            }
        }
        #expect(!file.isEmpty)
        if let folder = ProcessInfo.processInfo.environment["MIRROR_RENDER"] {
            try file.write(to: URL(fileURLWithPath: folder).appendingPathComponent("strip-\(name).png"))
        }
    }

    private func look(_ hue: CGFloat) -> AppLook {
        AppLook(package: "com.example.mail", name: "Mail", icon: PhonePicture.icon(TestHome.icon(hue: hue)),
                last: NSBitmapImageRep(data: SwitcherSamples.screen(hue: hue, width: 411, height: 891))?.cgImage)
    }

    @Test("Icon to app, and back")
    func stage() throws {
        let stage = AppStageView(frame: CGRect(origin: .zero, size: size))
        stage.reducesMotion = { false }
        stage.clock.isManual = true
        let icon = IconPlace(rect: CGRect(x: 145, y: 60, width: 48, height: 48))
        let layer = try #require(stage.layer)
        stage.open(look(0.6), from: icon)
        try strip("open", layer) { stage.clock.advance($0) }
        stage.clock.advance(3)
        stage.close(into: icon)
        try strip("close", layer) { stage.clock.advance($0) }
    }

    @Test("The row of the App Switcher comes in, and rolls")
    func deck() async throws {
        let view = SwitcherView(frame: CGRect(origin: .zero, size: size))
        view.reducesMotion = { false }
        view.clock.isManual = true
        let phone = SwitcherFakePhone(view.model, ["Mail", "Maps", "Bank", "Notes"])
        view.look = { AppLook(package: $0.package, name: $0.name, icon: $0.icon, last: $0.image) }
        view.present()
        #expect(await mainEventually { view.cards.count == phone.names.count && view.model.cards.allSatisfy { !$0.isWaiting } })
        let layer = try #require(view.layer)
        try strip("deck", layer) { view.clock.advance($0) }
        view.clock.advance(3)
        view.begin(at: CGPoint(x: 200, y: 400), time: 1)
        for step in 1...6 { view.move(by: CGVector(dx: 14, dy: 0), time: 1 + Double(step) * 0.016) }
        view.finish(at: 1.1)
        try strip("roll", layer) { view.clock.advance($0) }
    }
}
