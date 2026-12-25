import AppKit

/// For `mirror-desk launch-check`: the Mac's own Home in the real window, without a place on screen.
extension MirrorWindowController {
    /// What Home knows of the phone's apps.
    package struct HomeFacts {
        package let apps: Int
        package let icons: Int
        /// Apps whose own colour at the start is known.
        package let colours: Int
        /// 0.5 is a circle.
        package let iconCorner: CGFloat
    }

    package var homeFacts: HomeFacts? {
        guard isMacHomeActive, let homeCatalog, homeCatalog.hasSynced else { return nil }
        return HomeFacts(apps: homeCatalog.apps.count, icons: homeCatalog.apps.keys.filter { homeCatalog.icon(for: $0) != nil }.count,
                         colours: homeCatalog.apps.values.filter { $0.startColor != 0 }.count, iconCorner: homeCatalog.iconCorner)
    }

    package var isOnHome: Bool { isOnMacHome }
    /// The live picture of an app is what the user sees.
    package var showsApp: Bool { isMacHomeActive && homeScene == .app && !surface.isHidden }
    /// While an app opens: whether it is in front, and whether a new picture came. Nil when nothing opens.
    package var launching: (isInFront: Bool, hasPicture: Bool)? { pending.map { ($0.isInFront, $0.hasPicture) } }

    /// As a click on its icon does. False: Home does not know the app.
    package func openFromHome(package name: String) -> Bool {
        guard let app = homeCatalog?.info(forPackage: name)?.id else { return false }
        launch(app, from: IconPlace(rect: CGRect(x: 40, y: 80, width: 48, height: 48)))
        return true
    }

    /// The bar, dragged up and held there.
    package func holdBar() {
        homeBar(.moved(CGVector(dx: 0, dy: 120)))
        homeBar(.rested)
        homeBar(.ended(.recents))
    }

    /// Home or its app list, without glass and blur, which exist only on screen.
    package func drawHome(list: Bool) -> CGImage? {
        guard let macHome else { return nil }
        if list { macHome.openList() } else { macHome.closeOverlays() }
        window.contentView?.layoutSubtreeIfNeeded()
        guard let bitmap = macHome.bitmapImageRepForCachingDisplay(in: macHome.bounds) else { return nil }
        macHome.cacheDisplay(in: macHome.bounds, to: bitmap)
        if list { macHome.closeOverlays() }
        return bitmap.cgImage
    }

    /// How many of the phone's apps the user may uninstall, and whether `package` is one. It only asks. Nil without all answers.
    package func removableApps(package: String) async -> (count: Int, isRemovable: Bool)? {
        guard let homeCatalog else { return nil }
        var answers: [HomeAppId: Bool] = [:]
        let all = homeCatalog.allApps.map(\.id)
        for app in all {
            homeCatalog.checkUninstall(app) { answers[app] = $0 }
            for _ in 0..<200 where answers[app] == nil { try? await Task.sleep(for: .milliseconds(5)) }
            guard answers[app] != nil else { return nil }
        }
        return (answers.values.filter(\.self).count, answers.contains { $0.key.packageName == package && $0.value })
    }
}
