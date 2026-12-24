import CoreGraphics
import Foundation

/// Where the phone's window was, how large it was, and how large its text was.
struct WindowPlace: Codable, Equatable {
    var frame: CGRect
    var zoom: CGFloat

    private static let key = "MirrorWindow.place"

    static func load(from defaults: UserDefaults = .standard) -> WindowPlace? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(WindowPlace.self, from: $0) }
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    static func forget(in defaults: UserDefaults = .standard) { defaults.removeObject(forKey: key) }

    /// Nil when the screen it was on is gone or smaller now, so that no window opens out of reach.
    func usable(on screens: [CGRect], least: CGSize) -> WindowPlace? {
        guard zoom.isFinite, DisplayScale.zooms.contains(zoom), frame.width >= least.width, frame.height >= least.height else { return nil }
        // Rounding must not lose a window that fills the screen's height.
        return screens.contains { $0.insetBy(dx: -8, dy: -8).contains(frame) } ? self : nil
    }
}
