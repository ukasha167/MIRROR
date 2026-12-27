import AppKit
import MirrorLink

/// Home with invented apps.
extension ScreenGallery {
    private static let names = ["Phone", "Mail", "Maps", "Camera", "Bank", "Music", "Notes", "Clock", "Radio", "Weather", "Books", "Files"]

    public func runHome() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let window = dock.makeWindow()
        window.showMain(at: nil)
        window.show(nil)
        window.received(.status(PhoneStatus(battery: 80, charging: false, wifi: 3, mobile: 2, clock24: true, timeZone: "")))
        guard let home = window.macHome else { return }
        fill(home.catalog)
        let apps = Self.names.map(Self.app)
        home.catalog.edit { _ in
            var order = HomeOrder(dock: apps.prefix(4).map(HomeItem.app), grid: apps[4..<10].map(HomeItem.app))
            order = order.combine(draggedKey: apps[9].key, ontoKey: apps[8].key, folderName: "Travel")
            return order.putting(.app(apps[10]), at: 14, in: home.spots.layout.shape)
        }
        func shot(_ name: String, after time: Int = 900) async throws {
            try await Task.sleep(for: .milliseconds(time))
            try save(home, as: name)
        }
        try await shot("home")
        window.chrome.reveal.set(.notice, true)
        try await Task.sleep(for: .milliseconds(700))
        try save(window.chrome, as: "toolbar", sheet: ChromeLayout.windowCorner)
        window.chrome.reveal.set(.notice, false)
        if let folder = home.catalog.order.items.first(where: { if case .folder = $0 { true } else { false } }) { home.open(folder) }
        try await shot("folder")
        home.closeOverlays()
        try await shot("folder-closed")
        if let radio = home.catalog.apps.keys.first(where: { $0.component.contains("books") }) {
            home.catalog.ask = { [weak catalog = home.catalog] request in
                guard case .checkUninstall(let check) = request else { return }
                catalog?.received(.uninstalled(UninstallResult(request: check.request, outcome: .done, detail: "")))
            }
            home.beginDrag(.app(radio), at: CGPoint(x: 150, y: 300))
            try await shot("drag")
            if let place = home.dropBar.middle(of: .uninstall) { home.moveDrag(to: place, at: 1) }
            try await shot("drag-uninstall")
            home.endDrag(drops: true)
            try await shot("uninstall")
            home.endAlert()
        }
        home.openList()
        try await shot("list")
        home.veilUp()
        try await shot("list-resizing")
        home.veilDown()
        try await shot("list-again", after: 1500)
        window.close()
    }

    /// Quick Settings in the window itself: over Home and over an app's picture, where its blur has to reach both.
    func showQuickInWindow() async throws {
        let window = dock.makeWindow()
        window.showMain(at: nil)
        window.show(nil)
        window.received(.bars(BarsReserved(outcome: .done, detail: "")))
        window.received(.status(PhoneStatus(battery: 80, charging: false, wifi: 3, mobile: 2, clock24: true, timeZone: "")))
        guard let home = window.macHome, let quick = window.overlay?.quickSettings else { return }
        fill(home.catalog)
        home.catalog.edit { _ in HomeOrder(dock: Self.names.prefix(4).map { .app(Self.app($0)) }, grid: Self.names[4..<12].map { .app(Self.app($0)) }) }
        quick.model.apply(QuickSettingsState(wifi: 1, bluetooth: 0, doNotDisturb: 0, flashlight: 0, brightness: 40, volume: 30))
        for (name, step) in [("half", QuickPull.moved(70)), ("open", .ended(goes: true))] {
            quick.pull(step)
            try await Task.sleep(for: .milliseconds(800))
            try save(window, as: "quick-home-\(name)")
        }
        quick.model.close()
        window.received(.front(FrontApp(task: 1, app: "com.example.app", label: "Example", hidesTopBar: false, hidesBottomBar: false)))
        window.appIsThere()
        if let picture = Self.picture(230) {
            // Dark lines, as text has.
            CVPixelBufferLockBaseAddress(picture, [])
            if let base = CVPixelBufferGetBaseAddressOfPlane(picture, 0) {
                let row = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
                for line in stride(from: 4, to: 128, by: 8) { memset(base + line * row + 8, 30, 40) }
            }
            CVPixelBufferUnlockBaseAddress(picture, [])
            window.surface.frames.submit(pixelBuffer: picture)
        }
        try await Task.sleep(for: .milliseconds(500))
        try save(window, as: "quick-app-before")
        quick.model.open()
        try await Task.sleep(for: .milliseconds(800))
        try save(window, as: "quick-app")
        window.close()
    }

    /// A view alone, drawn into a file. macOS's glass exists only on screen: a dark `sheet` with this corner stands in for it.
    /// This works behind other windows and on a locked Mac.
    private func save(_ home: NSView, as name: String, sheet corner: CGFloat? = nil) throws {
        let scale: CGFloat = 2
        guard let layer = home.layer, let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: Int(home.bounds.width * scale), height: Int(home.bounds.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: scale, y: scale)
        home.layoutSubtreeIfNeeded()
        if let corner {
            context.addPath(CGPath(roundedRect: home.bounds, cornerWidth: corner, cornerHeight: corner, transform: nil))
            context.setFillColor(gray: 0.13, alpha: 1)
            context.fillPath()
        }
        layer.render(in: context)
        guard let image = context.makeImage() else { return }
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
    }

    private static func app(_ name: String) -> HomeAppId { HomeAppId(component: "com.example.\(name.lowercased())/.Main", profile: 0) }

    /// Answers as a phone does.
    private func fill(_ catalog: HomeCatalog) {
        let ask = catalog.ask
        defer { catalog.ask = ask }
        catalog.ask = { [weak catalog] request in
            guard case .list(let list) = request, let catalog else { return }
            for name in Self.names {
                catalog.received(.entry(AppEntry(request: list.request, component: Self.app(name).component, profile: 0, label: name, iconHash: 1, paused: false, work: false)))
            }
            catalog.received(.list(AppList(request: list.request, outcome: .done, count: UInt16(Self.names.count), detail: "", iconCorner: 500)))
        }
        catalog.sync()
        for (index, name) in Self.names.enumerated() {
            let icon = Self.icon(CGFloat(index) / CGFloat(Self.names.count))
            catalog.received(.icon(MirrorLink.AppIcon(request: 0, component: Self.app(name).component, profile: 0, png: icon, startColor: 0xFF20_2124)))
        }
    }

    private static func icon(_ hue: CGFloat) -> Data {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 144, pixelsHigh: 144, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext else { return Data() }
        context.setFillColor(NSColor(hue: hue, saturation: 0.65, brightness: 0.9, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 144, height: 144))
        context.setFillColor(.white)
        context.fillEllipse(in: CGRect(x: 46, y: 46, width: 52, height: 52))
        return bitmap.representation(using: .png, properties: [:]) ?? Data()
    }
}
