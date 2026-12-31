import CoreGraphics

/// The hand that pulls Quick Settings down over the screen, or pushes it up again.
enum QuickPull: Equatable {
    /// How far it went in the right direction, in points.
    case moved(CGFloat)
    /// It let go. `goes`: all the way. `speed` in points a second, in the right direction.
    case ended(goes: Bool, speed: CGFloat = 0)

    /// Less than this goes back, unless the hand is quick.
    static let least: CGFloat = 45
    /// Points a second.
    static let quick: CGFloat = 320
    /// Until then a click or a scroll may still be for the app.
    static let decision: CGFloat = 8

    static func ended(_ distance: CGFloat, speed: CGFloat) -> QuickPull { .ended(goes: goes(distance, speed: speed), speed: speed) }

    static func goes(_ distance: CGFloat, speed: CGFloat) -> Bool {
        speed > quick || speed > -quick && distance >= least
    }
}
