import AppKit
import MirrorLink

/// The phone's clock, signals and battery, drawn by the Mac over the free space at the top of the picture.
final class StatusBarView: NSView {
    private let clock = NSTextField(labelWithString: "")
    private let mobile = NSImageView(), wifi = NSImageView(), battery = NSImageView()
    private var tick: DispatchSourceTimer?

    /// Points for each dp.
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { restyle() } } }
    /// Radius of the picture's corners, in points: the texts stay clear of them.
    var corner: CGFloat = 0 { didSet { if corner != oldValue { needsLayout = true } } }
    var isOnLight = false { didSet { if isOnLight != oldValue { recolour() } } }
    var status: PhoneStatus? { didSet { if status != oldValue { update() } } }
    /// Tests replace it.
    var now: () -> Date = Date.init

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for view in [clock, mobile, wifi, battery] as [NSView] { addSubview(view) }
        for view in [mobile, wifi, battery] { view.imageScaling = .scaleNone }
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        restyle()
        update()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Clicks go to the app under it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // MARK: - What it says

    static func time(_ date: Date, _ status: PhoneStatus?) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = status.flatMap { TimeZone(identifier: $0.timeZone) } ?? .current
        format.dateFormat = status?.clock24 == false ? "h:mm" : "HH:mm"
        return format.string(from: date)
    }

    var timeShown: String { clock.stringValue }

    private func update() {
        clock.stringValue = Self.time(now(), status)
        let known = status
        show(mobile, "cellularbars", known.flatMap { Self.share($0.mobile, of: 4) })
        show(wifi, "wifi", known.flatMap { Self.share($0.wifi, of: 4) })
        let charge = known.flatMap { Self.share($0.battery, of: 100) }
        show(battery, Self.batterySymbol(charge ?? 1, charging: known?.charging == true), charge)
        needsLayout = true
        setAccessibilityLabel(description(known))
    }

    /// Nil when the phone does not know it.
    private static func share(_ value: UInt8, of whole: UInt8) -> Double? { value <= whole ? Double(value) / Double(whole) : nil }

    static func batterySymbol(_ charge: Double, charging: Bool) -> String {
        if charging { return "battery.100percent.bolt" }
        return "battery.\([0, 25, 50, 75, 100][Int((charge * 4).rounded())])percent"
    }

    private func description(_ status: PhoneStatus?) -> String {
        guard let status, status.battery <= 100 else { return "Phone: \(timeShown)" }
        return "Phone: \(timeShown), battery \(status.battery) percent\(status.charging ? ", charging" : "")"
    }

    private func show(_ view: NSImageView, _ name: String, _ value: Double?) {
        view.isHidden = value == nil
        guard let value else { return }
        view.image = NSImage(systemSymbolName: name, variableValue: value, accessibilityDescription: nil)
    }

    // MARK: - How it looks

    private func restyle() {
        clock.font = .monospacedDigitSystemFont(ofSize: 14 * zoom, weight: .semibold)
        for view in [mobile, wifi] { view.symbolConfiguration = .init(pointSize: 12.5 * zoom, weight: .semibold) }
        battery.symbolConfiguration = .init(pointSize: 15 * zoom, weight: .regular)
        recolour()
        needsLayout = true
    }

    private func recolour() {
        let colour: NSColor = isOnLight ? .black : .white
        if let layer, window != nil {
            let fade = CATransition()
            (fade.type, fade.duration) = (.fade, 0.2)
            layer.add(fade, forKey: "colour")
        }
        clock.textColor = colour
        for view in [mobile, wifi, battery] { view.contentTintColor = colour }
    }

    override func layout() {
        super.layout()
        let side = max(16 * zoom, corner * 0.75)
        func put(_ view: NSView, x: CGFloat) -> CGFloat {
            let size = view.fittingSize
            view.frame = CGRect(x: x, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
            return size.width
        }
        _ = put(clock, x: side)
        var x = bounds.width - side
        for view in [battery, wifi, mobile] where !view.isHidden {
            x -= view.fittingSize.width
            _ = put(view, x: x)
            x -= 4 * zoom
        }
    }

    // MARK: - The clock

    /// It ticks only while someone can see it.
    func run(_ isSeen: Bool) {
        guard isSeen != (tick != nil) else { return }
        tick?.cancel()
        tick = nil
        guard isSeen else { return }
        update()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        let rest = 60 - now().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        timer.schedule(wallDeadline: .now() + rest, repeating: 60, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.update() } }
        timer.resume()
        tick = timer
    }

    var isRunning: Bool { tick != nil }
}
