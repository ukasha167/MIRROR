import AppKit
import SwiftUI

/// Lies over the picture while there is none, or while it is old. From back to front: glass that shows the
/// desktop, the moving wallpaper, the texts.
final class ConnectView: NSView {
    private let glass = ConnectView.makeGlass()
    let waves = WaveView()
    private let model = ConnectModel()
    private let texts: NSHostingView<ConnectTexts>

    var onAction: (ConnectScreen.Action) -> Void {
        get { model.onAction }
        set { model.onAction = newValue }
    }

    private(set) var screen: ConnectScreen?
    /// Nothing of the picture is visible any more.
    var onCovered: () -> Void = {}
    /// The picture is not to be seen, or will not be in a moment.
    var covers: Bool { screen.map { $0.background != .picture } ?? false }

    private static let wallpaperIn = 0.6
    private static let wallpaperOut = 0.8
    private static let leaving = 0.3
    /// The picture blurs in 0.25 s. The connect screen comes in over it meanwhile and after.
    private static let covering = 0.6

    init() {
        texts = NSHostingView(rootView: ConnectTexts(model: model))
        super.init(frame: .zero)
        wantsLayer = true
        texts.sizingOptions = []
        for view in [glass, waves, texts] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        waves.alphaValue = 0
        glass.alphaValue = 0
        isHidden = true
        waves.backdrop = Backdrop(wallpaper: nil)
        model.isOnDark = waves.backdrop?.isDark ?? false
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func setWallpaper(_ picture: CGImage?) {
        waves.backdrop = Backdrop(wallpaper: picture)
        colour()
    }

    /// Nil: the picture has the window for itself.
    func show(_ screen: ConnectScreen?, animated: Bool = true) {
        let old = self.screen
        guard screen != old else { return }
        self.screen = screen
        colour()
        guard let screen else { return leave(animated) }
        let isNew = isHidden || old == nil
        let hasCovered = old.map { $0.background != .picture } ?? false
        isHidden = false
        model.screen = screen
        // The keyboard stays where it is, so VoiceOver would not notice.
        if old?.spoken != screen.spoken { announce(screen.spoken) }
        if isNew { fade(self, to: 1, during: !animated ? 0 : covers ? Self.covering : Self.leaving) { [weak self] in self?.covered() } }
        let hasWallpaper = screen.background == .wallpaper
        // Coming from no screen at all, the background is there at once.
        let time = isNew || !animated ? 0 : hasWallpaper ? Self.wallpaperIn : Self.wallpaperOut
        fade(waves, to: hasWallpaper ? 1 : 0, during: time)
        // The wallpaper covers it, so the glass only has to come and go for the blurred picture.
        fade(glass, to: covers ? 1 : 0, during: isNew || !animated ? 0 : Self.leaving) { [weak self] in
            if !isNew, !hasCovered { self?.covered() }
        }
        waves.move(hasWallpaper ? 1 - 0.8 * screen.progress : 0)
    }

    private func covered() { if covers { onCovered() } }

    private func leave(_ animated: Bool) {
        waves.move(0)
        fade(self, to: 0, during: animated ? Self.leaving : 0) { [weak self] in
            guard let self, self.screen == nil else { return }
            isHidden = true
            model.screen = nil
        }
    }

    /// Light letters on a dark wallpaper, and on the last picture, whose colours nobody knows: there the
    /// letters have a dark veil behind them.
    private func colour() {
        let isPicture = screen?.background == .picture
        model.isOnDark = isPicture || waves.backdrop?.isDark ?? false
        guard let layer else { return }
        let veil = CABasicAnimation(keyPath: "backgroundColor")
        veil.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
        veil.duration = Self.leaving
        layer.backgroundColor = CGColor(gray: 0, alpha: isPicture ? 0.35 : 0)
        layer.add(veil, forKey: "veil")
    }

    private func fade(_ view: NSView, to alpha: CGFloat, during time: Double, then done: @escaping @MainActor () -> Void = {}) {
        guard time > 0 else {
            view.alphaValue = alpha
            return done()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = time
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            view.animator().alphaValue = alpha
        } completionHandler: { MainActor.assumeIsolated(done) }
    }

    /// Only macOS can blur the desktop behind the window.
    private static func makeGlass() -> NSView {
        let blur = NSVisualEffectView()
        blur.material = .underWindowBackground
        blur.blendingMode = .behindWindow
        blur.state = .active
        return blur
    }

    // MARK: - Mouse

    /// Everything but its buttons moves the window: there is nothing to touch yet.
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Files and scrolling have nowhere to go while there is no picture.
    override func scrollWheel(with event: NSEvent) {}
}
