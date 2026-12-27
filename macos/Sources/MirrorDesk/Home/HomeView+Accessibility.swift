import AppKit

/// Home for VoiceOver: a button for each icon that can be seen, with the commands of its menu as actions.
extension HomeView {
    /// "Bank", "Bank, work", "Travel, folder, 3 apps".
    func name(of item: HomeItem) -> String {
        switch item {
        case .app(let app): catalog.spokenName(of: app)
        case .folder(let folder): words("\(folder.name.isEmpty ? words("Folder") : folder.name), folder, \(folder.apps.count) apps")
        }
    }

    override func accessibilityChildren() -> [Any]? {
        if let alert { return [alert] }
        if folder.isOpen { return [folder] }
        if listShare.target > 0 { return [list] }
        let places = seenPlaces, keys = HomeFocus.inOrder(places)
        let (inGrid, inDock) = (keys.filter { gridPlaces[$0] != nil }, keys.filter { gridPlaces[$0] == nil })
        let page = pageCount < 2 ? [] : [PageElement(page: currentPage, of: pageCount, frame: spots.capsule, in: self) { [weak self] step in
            guard let self else { return }
            turn(to: currentPage + step)
        }]
        return inGrid.compactMap { element($0, places) } + page as [Any] + [capsule] + inDock.compactMap { element($0, places) }
    }

    override func accessibilitySelectedChildren() -> [Any]? {
        accessibilityChildren()?.filter { ($0 as? PressElement)?.isAccessibilitySelected() == true }
    }

    override func accessibilityHitTest(_ point: NSPoint) -> Any? { child(at: point) }

    private func element(_ key: String, _ places: [String: CGRect]) -> PressElement? {
        guard let item = catalog.order.find(key), let place = places[key] else { return nil }
        let isInDock = gridPlaces[key] == nil
        // Home may have changed since VoiceOver read it.
        func act(_ run: @escaping @MainActor (HomeView, HomeItem) -> Void) -> @MainActor () -> Void {
            { [weak self] in if let self, let item = catalog.order.find(key) { run(self, item) } }
        }
        let moves = [PressElement.Action(name: words("Move Left"), run: act { $0.move($1, .left) }),
                     PressElement.Action(name: words("Move Right"), run: act { $0.move($1, .right) })]
        return PressElement(
            name(of: item), value: isInDock ? words("In the dock") : nil, frame: place, in: self, isSelected: key == selected,
            actions: HomeMenu.actions(of: menu(for: item)) + moves, press: act { $0.open($1) })
    }

    func menu(for item: HomeItem) -> NSMenu {
        HomeMenu.onHome(item, catalog, open: { [weak self] in self?.open(item) }, uninstall: { [weak self] in self?.offerUninstall($0) })
    }

    /// From a menu: nobody knows yet whether the phone allows it.
    func offerUninstall(_ app: HomeAppId) {
        let name = catalog.info(for: app)?.label ?? app.packageName
        let limit = DispatchWorkItem { [weak self] in self?.say(words("The phone does not answer. Try again when it is connected.")) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: limit)
        catalog.checkUninstall(app) { [weak self] isAllowed in
            guard let self, !limit.isCancelled else { return }
            limit.cancel()
            if isAllowed { askToUninstall(app) } else { say(words("\(name) is part of the phone and cannot be uninstalled")) }
        }
    }
}

extension HomeCatalog {
    func spokenName(of app: HomeAppId) -> String {
        guard let info = info(for: app) else { return app.packageName }
        return info.label + (info.isWork ? ", " + words("work") : "") + (info.paused ? ", " + words("paused") : "")
    }
}
