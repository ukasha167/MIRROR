import AppKit
import MirrorDesk

// Mirror in the Dock: one window with the phone in it. Everything is in MirrorDesk, where tests reach it.
let app = NSApplication.shared
let controller = DockController()
app.delegate = controller
app.setActivationPolicy(.regular)
app.run()
