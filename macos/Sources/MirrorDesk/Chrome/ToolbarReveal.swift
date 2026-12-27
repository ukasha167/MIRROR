import MirrorLink

/// Decides when the toolbar of a phone window shows. It shows at once when there is a reason, and
/// hides 100 ms after the last reason went, as iPhone Mirroring does. The wait covers a pointer that
/// leaves the edge for a moment. Without a change nothing runs.
@MainActor
final class ToolbarReveal {
    enum Reason {
        /// The pointer is near the top.
        case pointer
        /// A button of the toolbar has the keyboard.
        case keyboard
        /// The toolbar tells something about the connection.
        case notice
        /// Files move, and one of its buttons shows how far they are.
        case transfer
        /// The recent files are open: the drawer is part of the sheet, or the pop-up hangs from one of its buttons.
        case shelf
        /// A copy reached the other side.
        case copy
        /// "Always Show Toolbar" in the menu.
        case always
    }

    static let delay = Duration.milliseconds(100)

    private(set) var isShown = false
    var onChange: (Bool) -> Void = { _ in }
    private var reasons: Set<Reason> = []
    private var hiding: Task<Void, Never>?
    private let clock: any LinkClock

    init(clock: any LinkClock = SystemLinkClock()) { self.clock = clock }

    func set(_ reason: Reason, _ holds: Bool) {
        if holds {
            reasons.insert(reason)
            hiding?.cancel()
            hiding = nil
            change(to: true)
        } else if reasons.remove(reason) != nil, reasons.isEmpty {
            hideLater()
        }
    }

    /// For a window that goes away.
    func hideNow() {
        reasons.formIntersection([.always, .transfer])
        hiding?.cancel()
        hiding = nil
        change(to: !reasons.isEmpty)
    }

    private func hideLater() {
        let (clock, end) = (self.clock, self.clock.now + Self.delay)
        hiding = Task { [weak self] in
            try? await clock.sleep(until: end)
            guard !Task.isCancelled else { return }
            self?.hiding = nil
            self?.change(to: false)
        }
    }

    private func change(to shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        onChange(shown)
    }
}
