import AppKit
import MirrorLink

/// The phone's clock, signals and battery, drawn by the Mac over the free space at the top of the picture.
final class StatusBarView: NSView {
    private let clock = NSTextField(labelWithString: "")
    private let mobile = NSImageView(), wifi = NSImageView(), battery = BatteryView()
    private var tick: DispatchSourceTimer?

    /// Points for each dp.
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { restyle() } } }
    var isOnLight = false { didSet { if isOnLight != oldValue { recolour() } } }
    var status: PhoneStatus? { didSet { if status != oldValue { update() } } }
    /// The size of the texts and the number in the battery.
    var style: PhoneStyle? { didSet { if style != oldValue { restyle(); update() } } }
    /// Tests replace it.
    var now: () -> Date = Date.init

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for view in [clock, mobile, wifi, battery] as [NSView] { addSubview(view) }
        for view in [mobile, wifi] { view.imageScaling = .scaleNone }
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
        battery.look.charge = known.flatMap { $0.battery <= 100 ? Int($0.battery) : nil }
        battery.look.isCharging = known?.charging == true
        battery.look.showsNumber = style?.batteryPercent == true
        battery.isHidden = battery.look.charge == nil
        needsLayout = true
        // VoiceOver reads the value of a text.
        setAccessibilityLabel(description(known))
        setAccessibilityValue(description(known))
    }

    /// Nil when the phone does not know it.
    private static func share(_ value: UInt8, of whole: UInt8) -> Double? { value <= whole ? Double(value) / Double(whole) : nil }

    private func description(_ status: PhoneStatus?) -> String {
        guard let status, status.battery <= 100 else { return words("Phone: \(timeShown)") }
        let charge = Int(status.battery)
        return status.charging ? words("Phone: \(timeShown), battery \(charge) percent, charging") : words("Phone: \(timeShown), battery \(charge) percent")
    }

    private func show(_ view: NSImageView, _ name: String, _ value: Double?) {
        view.isHidden = value == nil
        guard let value else { return }
        view.image = NSImage(systemSymbolName: name, variableValue: value, accessibilityDescription: nil)
    }

    // MARK: - How it looks

    /// Android draws its bar as large as the text that the user chose.
    private var textZoom: CGFloat {
        let chosen = CGFloat(style?.textScale ?? 0) / 100
        return zoom * (chosen > 0 ? chosen.clamped(to: Self.textScales) : 1)
    }
    private static let textScales: ClosedRange<CGFloat> = 0.8...2

    private func restyle() {
        clock.font = .monospacedDigitSystemFont(ofSize: 14 * textZoom, weight: .semibold)
        for view in [mobile, wifi] { view.symbolConfiguration = .init(pointSize: 12.5 * textZoom, weight: .semibold) }
        battery.look.scale = textZoom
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
        for view in [mobile, wifi] { view.contentTintColor = colour }
        battery.look.isOnLight = isOnLight
    }

    override func layout() {
        super.layout()
        func put(_ view: NSView, x: CGFloat) -> CGFloat {
            let size = view.fittingSize
            view.frame = CGRect(x: x, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
            return size.width
        }
        _ = put(clock, x: max(12 * zoom, IPhoneShape.clock * zoom - clock.fittingSize.width / 2))
        var x = bounds.width - IPhoneShape.battery * zoom
        for view in [battery, wifi, mobile] as [NSView] where !view.isHidden {
            x -= view.fittingSize.width
            _ = put(view, x: x)
            x -= 6 * zoom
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
