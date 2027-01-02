import AppKit
import MirrorRenderer

/// Notes how the owner scrolls, in a window with a long text. It saves times and distances, and nothing of what is on the screen.
@MainActor
struct ScrollRecord {
    let file: URL
    let seconds: Int

    private final class Paper: NSScrollView {
        var onStep: (NSEvent) -> Void = { _ in }
        override func scrollWheel(with event: NSEvent) {
            onStep(event)
            super.scrollWheel(with: event)
        }
    }

    func callAsFunction() async throws {
        ScrollStage.runApp()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 760), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Scroll here"
        let paper = Paper(frame: .zero)
        let text = NSTextView(frame: CGRect(x: 0, y: 0, width: 420, height: 760))
        text.isEditable = false
        text.font = .systemFont(ofSize: 15)
        text.isVerticallyResizable = true
        text.string = (1...1500).map { "Line \($0): scroll slowly, fast, fling it, stop it, and turn back." }.joined(separator: "\n")
        (paper.documentView, paper.hasVerticalScroller) = (text, true)
        window.contentView = paper
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        defer { window.close() }

        var steps: [ScrollGesture.Step] = []
        var first: Double?
        paper.onStep = { event in
            // The Mac's own fling after the release is not the fingers'.
            guard event.momentumPhase.isEmpty, let phase = Self.phase(event.phase) else { return }
            if first == nil { first = event.timestamp - 0.1 }
            steps.append(.init(time: event.timestamp - (first ?? 0), phase: phase, dx: event.scrollingDeltaX, dy: event.scrollingDeltaY))
        }
        print("Scroll in the window for \(seconds) s: slowly, fast, fling, stop, turn back. It starts with your first touch.")
        while first == nil { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .seconds(seconds))
        let gesture = ScrollGesture(steps: steps)
        guard gesture.drags.count >= 5 else { throw CheckFailure("only \(gesture.drags.count) movements. Expected 5 or more") }
        try gesture.text.write(to: file, atomically: true, encoding: .utf8)
        print("PASS: \(gesture.drags.count) movements, \(steps.count) steps, saved to \(file.path)")
    }

    private static func phase(_ phase: NSEvent.Phase) -> ScrollGesture.Phase? {
        if phase.contains(.mayBegin) { return .rest }
        if phase.contains(.began) { return .began }
        if phase.contains(.changed) { return .changed }
        if phase.contains(.ended) { return .ended }
        return phase.contains(.cancelled) ? .cancelled : nil
    }
}
