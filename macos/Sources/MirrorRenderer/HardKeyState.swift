import AppKit
import MirrorLink

/// The keys that are down on the phone's hardware keyboard. Each change makes a report of all of them.
struct HardKeyState {
    static let control: UInt8 = 1, shift: UInt8 = 2, alt: UInt8 = 4
    /// One report has no room for more.
    static let mostKeys = 6

    var isReady = false
    private var down: [(mac: UInt16, usage: UInt8)] = []
    private var modifiers: UInt8 = 0
    private var capsLock = false

    /// Nil when this has to go as text: the Mac's layout or Option gives another character than the phone would.
    /// Android repeats a held key by itself. The Mac's repeats go too, because the phone may have let go of it.
    mutating func press(_ event: NSEvent) -> [HardKeys]? {
        guard isReady else { return nil }
        let flags = event.modifierFlags
        let isShortcut = flags.contains(.command) || flags.contains(.control)
        guard let usage = isShortcut ? HardKeyMap.usage(forShortcut: event) : HardKeyMap.usage(typing: event) else { return nil }
        capsLock = flags.contains(.capsLock)
        modifiers = Self.modifiers(flags)
        if flags.contains(.command) {
            // macOS reports no release while Command is down, so the key goes up at once.
            let others = down.map(\.usage).filter { $0 != usage }.prefix(Self.mostKeys - 1)
            let tap = HardKeys(modifiers: modifiers | Self.control, capsLock: capsLock, keys: Data(others + [usage]))
            return [tap, report]
        }
        if !down.contains(where: { $0.mac == event.keyCode || $0.usage == usage }) {
            guard down.count < Self.mostKeys else { return [] }
            down.append((event.keyCode, usage))
        }
        return [report]
    }

    /// Nil when the phone does not hold the key.
    mutating func release(_ key: UInt16) -> HardKeys? {
        guard let index = down.firstIndex(where: { $0.mac == key }) else { return nil }
        down.remove(at: index)
        return report
    }

    /// Games use Shift and Control alone. In a text field these belong to the Mac's input method.
    mutating func modifiers(_ flags: NSEvent.ModifierFlags, inText: Bool) -> HardKeys? {
        let new = inText ? 0 : Self.modifiers(flags)
        guard isReady, new != modifiers else { return nil }
        modifiers = new
        return report
    }

    mutating func releaseAll() -> HardKeys? {
        guard !down.isEmpty || modifiers != 0 else { return nil }
        down = []
        modifiers = 0
        return report
    }

    private var report: HardKeys { HardKeys(modifiers: modifiers, capsLock: capsLock, keys: Data(down.map(\.usage))) }

    /// Command counts only together with a key.
    private static func modifiers(_ flags: NSEvent.ModifierFlags) -> UInt8 {
        (flags.contains(.control) ? control : 0) | (flags.contains(.shift) ? shift : 0) | (flags.contains(.option) ? alt : 0)
    }
}
