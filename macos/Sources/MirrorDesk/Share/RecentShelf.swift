import AppKit
import MirrorLink

/// The recent files in a pop-up of the toolbar's button, for a window without room for the drawer.
@MainActor
final class RecentShelf: NSObject, NSPopoverDelegate {
    static let size = CGSize(width: 340, height: 400)

    let grid: RecentGrid
    private let popover = NSPopover()
    var onShown: (Bool) -> Void = { _ in }

    init(_ center: ShareCenter) {
        grid = RecentGrid(center)
        super.init()
        let controller = NSViewController()
        controller.view = grid.view
        // A popover takes its size from the constraints.
        NSLayoutConstraint.activate([
            grid.view.widthAnchor.constraint(equalToConstant: Self.size.width), grid.view.heightAnchor.constraint(equalToConstant: Self.size.height),
        ])
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.delegate = self
    }

    var isShown: Bool { popover.isShown }

    func toggle(from button: NSView) {
        if popover.isShown { return popover.performClose(nil) }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .maxY)
        grid.isShown = true
        onShown(true)
        grid.load()
    }

    func popoverDidClose(_ notification: Notification) {
        grid.isShown = false
        onShown(false)
    }
}
