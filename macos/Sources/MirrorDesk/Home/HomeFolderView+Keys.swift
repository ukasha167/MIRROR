import AppKit

/// An open folder for the keyboard and for VoiceOver. Arrows choose, Return opens, Tab goes to the name, Escape closes.
extension HomeFolderView {
    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 53: close()
        case 48: focusName()
        case 36, 76, 49: if !event.isARepeat, let selected { launch(selected) }
        case 123: select(by: -1)
        case 124: select(by: 1)
        case 125: select(by: columns)
        case 126: select(by: -columns)
        default: super.keyDown(with: event)
        }
    }

    private func select(by step: Int) {
        guard !cells.isEmpty else { return }
        select(selected.map { min(max($0 + step, 0), cells.count - 1) } ?? 0)
        if let app = selected.flatMap(app) { announce(catalog.spokenName(of: app)) }
        NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
    }

    override func showContextMenuForSelection(_ sender: Any?) {
        guard let selected, let menu = menu(at: selected) else { return }
        let place = frame(at: selected)
        menu.popUp(positioning: nil, at: CGPoint(x: place.midX, y: place.midY), in: self)
    }

    override func accessibilityLabel() -> String? {
        id.flatMap { catalog.order.folder($0) }.map { $0.name.isEmpty ? words("Folder") : $0.name }
    }

    override func accessibilityChildren() -> [Any]? {
        guard isOpen else { return [] }
        return [nameField] + cells.indices.compactMap { index -> PressElement? in
            guard let app = app(index), let menu = menu(at: index) else { return nil }
            return PressElement(catalog.spokenName(of: app), frame: frame(at: index), in: self, isSelected: index == selected, actions: HomeMenu.actions(of: menu)) { [weak self] in
                guard let self, let index = cells.firstIndex(where: { $0.item == .app(app) }) else { return }
                launch(index)
            }
        } as [Any]
    }

    override func accessibilityPerformCancel() -> Bool {
        close()
        return true
    }

    override func accessibilityHitTest(_ point: NSPoint) -> Any? { child(at: point) }
}
