import AppKit
@testable import MirrorDesk
@testable import MirrorLink

/// A Home of its own for each test. The real one is the user's.
@MainActor
enum TestHome {
    static func app(_ name: String) -> HomeAppId { HomeAppId(component: "com.example.\(name.lowercased())/.Main", profile: 0) }

    /// A Home with these apps: the first four in the dock, the next ones on the page, `extra` only in the app list.
    static func store(_ names: [String], extra: [String] = []) -> HomeStore {
        let store = HomeStore.throwaway(), all = names + extra
        store.saveApps(all.map { HomeAppInfo(id: app($0), label: $0, iconHash: 1, startColor: 0xFF20_6040) })
        store.saveOrder(HomeOrder(dock: names.prefix(4).map { .app(app($0)) }, grid: names.dropFirst(4).map { .app(app($0)) }))
        for (index, name) in all.enumerated() { store.saveIcon(icon(hue: CGFloat(index) * 0.13), for: app(name)) }
        return store
    }

    /// A full square, as the phone sends it.
    static func icon(hue: CGFloat) -> Data {
        SwitcherSamples.file(.png, width: 112, height: 112) { context in
            context.setFillColor(NSColor(hue: hue.truncatingRemainder(dividingBy: 1), saturation: 0.65, brightness: 0.9, alpha: 1).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 112, height: 112))
            context.setFillColor(.white)
            context.fillEllipse(in: CGRect(x: 36, y: 36, width: 40, height: 40))
        }
    }

    static func mouse(_ type: NSEvent.EventType, _ point: CGPoint, at time: Double, in window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: time, windowNumber: window.windowNumber, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    /// Two fingers on the trackpad. `up`: how far they move upwards.
    static func fingers(_ phase: NSEvent.Phase, right: CGFloat = 0, up: CGFloat = 0) -> NSEvent {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(up), wheel2: Int32(right), wheel3: 0)!
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        // The numbers of `CGScrollPhase`, which are not those of `NSEvent.Phase`.
        let number: Int64 = phase == .began ? 1 : phase == .changed ? 2 : 4
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: number)
        return NSEvent(cgEvent: event)!
    }
}
