import AppKit
import QuartzCore

/// The small piece of glass above the dock: "Search", and the page dots while a page moves.
final class HomeCapsuleView: NSView {
    var onSearch: () -> Void = {}
    let glass = GlassPanel()
    private let search = NSView(), icon = NSImageView(), label = NSTextField(labelWithString: words("Search"))
    private let dots = NSView()
    private var dotLayers: [CALayer] = []
    private var rest: DispatchWorkItem?
    private(set) var showsDots = false
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { style() } } }
    var isOnLight = false {
        didSet {
            guard isOnLight != oldValue else { return }
            glass.isOnLight = isOnLight
            style()
        }
    }
    private var ink: CGFloat { isOnLight ? 0.1 : 1 }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(glass)
        icon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        for view in [search, dots] {
            view.wantsLayer = true
            glass.content.addSubview(view)
        }
        for view in [icon, label] { search.addSubview(view) }
        dots.alphaValue = 0
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(words("Search apps"))
        style()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func accessibilityPerformPress() -> Bool {
        onSearch()
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseDown(with event: NSEvent) { search.alphaValue = 0.5 }

    override func mouseUp(with event: NSEvent) {
        search.alphaValue = showsDots ? 0 : 1
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onSearch() }
    }

    /// A longer word in another language gets a wider pill.
    func size(at zoom: CGFloat) -> CGSize { CGSize(width: max((82 * zoom).rounded(), (icon.fittingSize.width + label.fittingSize.width + 27 * zoom).rounded()), height: (29 * zoom).rounded()) }

    private func style() {
        label.font = .systemFont(ofSize: max(9, 12 * zoom), weight: .medium)
        label.textColor = NSColor(white: ink, alpha: 1)
        icon.symbolConfiguration = .init(pointSize: max(8, 10.5 * zoom), weight: .semibold)
        icon.contentTintColor = NSColor(white: ink, alpha: 1)
        needsLayout = true
    }

    /// `rests`: the page stands still, and the word comes back soon.
    func show(page: Int, of count: Int, rests: Bool) {
        rest?.cancel()
        guard count > 1 else { return change(toDots: false) }
        while dotLayers.count < count {
            let dot = CALayer()
            dot.actions = ["position": NSNull(), "bounds": NSNull()]
            dots.layer?.addSublayer(dot)
            dotLayers.append(dot)
        }
        while dotLayers.count > count { dotLayers.removeLast().removeFromSuperlayer() }
        for (index, dot) in dotLayers.enumerated() { dot.backgroundColor = CGColor(gray: ink, alpha: index == page ? 1 : 0.38) }
        placeDots()
        change(toDots: true)
        guard rests else { return }
        let work = DispatchWorkItem { [weak self] in self?.change(toDots: false) }
        rest = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    private func change(toDots: Bool) {
        guard showsDots != toDots else { return }
        showsDots = toDots
        NSAnimationContext.runAnimationGroup {
            $0.duration = window?.isVisible == true ? 0.16 : 0
            search.animator().alphaValue = toDots ? 0 : 1
            dots.animator().alphaValue = toDots ? 1 : 0
        }
    }

    override func layout() {
        super.layout()
        glass.frame = bounds
        glass.corner = bounds.height / 2
        search.frame = bounds
        dots.frame = bounds
        let (picture, text) = (icon.fittingSize, label.fittingSize)
        let start = ((bounds.width - picture.width - text.width - 3 * zoom) / 2).rounded()
        icon.frame = turned(CGRect(x: start, y: ((bounds.height - picture.height) / 2).rounded(), width: picture.width, height: picture.height))
        label.frame = turned(CGRect(x: start + picture.width + 3 * zoom, y: ((bounds.height - text.height) / 2).rounded(), width: text.width, height: text.height))
        placeDots()
    }

    private func placeDots() {
        let side = 6 * zoom, gap = 6 * zoom, count = CGFloat(dotLayers.count)
        // Many pages have to fit too.
        let fit = min(1, (bounds.width - 16 * zoom) / max(1, count * side + (count - 1) * gap))
        let start = (bounds.width - (count * side + (count - 1) * gap) * fit) / 2
        for (index, dot) in dotLayers.enumerated() {
            dot.frame = CGRect(x: start + CGFloat(index) * (side + gap) * fit, y: (bounds.height - side * fit) / 2, width: side * fit, height: side * fit)
            dot.cornerRadius = side * fit / 2
        }
    }
}
